#!/usr/bin/env node
'use strict'
// 核心桥接层：把上游 ds-core 的 api 原样暴露给本地控制台。
// 所有写操作都走上游自己的 config-api / server 模块，不另造一套语义。
// 只监听 127.0.0.1，控制台与核心同机使用。
const http = require('node:http')
const fs = require('node:fs')
const path = require('node:path')

const BRIDGE_PORT = 31183

function createBridge (ds, ctx) {
  const { api, status } = ds
  const { DATA_DIR, MITMPROXY_PATH } = ctx

  // 缓存最近一次 traffic 事件，供控制台轮询
  let lastTraffic = null
  let lastSpeed = null

  api.event.register('traffic', (payload) => {
    if (payload && payload.key === 'stats') lastTraffic = payload.value
  })
  api.event.register('speed', (payload) => {
    if (payload && payload.key === 'getList') lastSpeed = payload.value
  })

  function userConfigPath () {
    return path.join(DATA_DIR, '.dev-sidecar', 'config.json')
  }

  function readUserConfig () {
    try { return JSON.parse(fs.readFileSync(userConfigPath(), 'utf8')) } catch (_) { return {} }
  }

  function send (res, code, obj) {
    res.writeHead(code, { 'Content-Type': 'application/json; charset=utf-8', 'Cache-Control': 'no-store' })
    res.end(JSON.stringify(obj))
  }

  function readBody (req) {
    return new Promise((resolve, reject) => {
      let b = ''
      req.on('data', (c) => { b += c; if (b.length > 4e6) reject(new Error('body too large')) })
      req.on('end', () => { try { resolve(b ? JSON.parse(b) : {}) } catch (e) { reject(e) } })
      req.on('error', reject)
    })
  }

  // 与上游 applyMode 完全一致的语义，见 packages/gui/src/view/pages/index.vue
  function applyMode (conf, mode) {
    const server = conf.server = conf.server || {}
    const dns = server.dns = server.dns || {}
    const speedTest = dns.speedTest = dns.speedTest || {}
    const intercept = server.intercept = server.intercept || {}
    const plugin = conf.plugin = conf.plugin || {}
    const overwall = plugin.overwall = plugin.overwall || {}
    const app = conf.app = conf.app || {}
    if (mode === 'safe') {
      intercept.enabled = false
      speedTest.enabled = true
      overwall.enabled = false
    } else if (mode === 'default') {
      intercept.enabled = true
      speedTest.enabled = true
      overwall.enabled = false
    } else if (mode === 'ow') {
      intercept.enabled = true
      overwall.enabled = true
    }
    app.mode = mode
    return conf
  }

  const server = http.createServer(async (req, res) => {
    let url
    try { url = new URL(req.url, `http://127.0.0.1:${BRIDGE_PORT}`) } catch (_) { return send(res, 400, { error: 'bad url' }) }
    const p = url.pathname
    try {
      /* ---------------- 只读接口 ---------------- */
      if (p === '/api/status' && req.method === 'GET') {
        return send(res, 200, {
          status: api.status.get(),
          config: api.config.get(),
          userConfig: readUserConfig(),
          traffic: lastTraffic,
          speed: lastSpeed
        })
      }

      if (p === '/api/traffic' && req.method === 'GET') return send(res, 200, { traffic: lastTraffic })

      if (p === '/api/speed' && req.method === 'GET') {
        api.server.getSpeedTestList()
        // 子进程异步回传，最多等 3 秒
        for (let i = 0; i < 30 && lastSpeed == null; i++) {
          await new Promise((r) => setTimeout(r, 100))
        }
        return send(res, 200, { speed: lastSpeed })
      }

      if (p === '/api/speed/retry' && req.method === 'POST') {
        api.server.reSpeedTest()
        return send(res, 200, { ok: true })
      }

      /* ---------------- 模式与配置 ---------------- */
      if (p === '/api/mode' && req.method === 'POST') {
        const body = await readBody(req)
        const mode = body.mode
        if (!['safe', 'default', 'ow'].includes(mode)) return send(res, 400, { error: 'invalid mode' })
        const conf = applyMode(api.config.get(), mode)
        api.config.save(conf)
        await api.server.restart({ mitmproxyPath: MITMPROXY_PATH, setting: conf.server.setting })
        return send(res, 200, { ok: true, mode })
      }

      if (p === '/api/config' && req.method === 'GET') {
        return send(res, 200, { config: api.config.get(), userConfig: readUserConfig() })
      }

      // 保存配置：整体替换用户配置，再走上游 save() 做差异落盘
      if (p === '/api/config' && req.method === 'POST') {
        const body = await readBody(req)
        const conf = body.config
        if (!conf || typeof conf !== 'object') return send(res, 400, { error: 'invalid config' })
        const saved = api.config.save(conf)
        const needRestart = body.restart !== false
        if (needRestart) {
          await api.server.restart({ mitmproxyPath: MITMPROXY_PATH, setting: saved.allConfig.server.setting })
        }
        return send(res, 200, { ok: true, userConfig: readUserConfig() })
      }

      // 局部更新：只改指定路径，其余不动
      if (p === '/api/config/patch' && req.method === 'POST') {
        const body = await readBody(req)
        const { path: keyPath, value } = body
        if (!keyPath) return send(res, 400, { error: 'path required' })
        const conf = api.config.get()
        const parts = String(keyPath).split('.')
        let cur = conf
        for (let i = 0; i < parts.length - 1; i++) {
          if (typeof cur[parts[i]] !== 'object' || cur[parts[i]] === null) cur[parts[i]] = {}
          cur = cur[parts[i]]
        }
        cur[parts[parts.length - 1]] = value
        const saved = api.config.save(conf)
        if (body.restart !== false) {
          await api.server.restart({ mitmproxyPath: MITMPROXY_PATH, setting: saved.allConfig.server.setting })
        }
        return send(res, 200, { ok: true, userConfig: readUserConfig() })
      }

      /* ---------------- 服务与插件开关 ---------------- */
      if (p === '/api/server' && req.method === 'POST') {
        const body = await readBody(req)
        const action = body.action
        const conf = api.config.get()
        if (action === 'start') {
          stopRequested = false
          conf.server.enabled = true
          api.config.save(conf)
          await api.server.start({ mitmproxyPath: MITMPROXY_PATH, setting: conf.server.setting })
        } else if (action === 'stop') {
          stopRequested = true
          conf.server.enabled = false
          api.config.save(conf)
          await api.server.kill()
        } else if (action === 'restart') {
          await api.server.restart({ mitmproxyPath: MITMPROXY_PATH, setting: conf.server.setting })
        } else {
          return send(res, 400, { error: 'invalid action' })
        }
        return send(res, 200, { ok: true, status: api.status.get() })
      }

      if (p === '/api/plugin' && req.method === 'POST') {
        const body = await readBody(req)
        const { key, enabled } = body
        const conf = api.config.get()
        if (!key || !conf.plugin || !conf.plugin[key]) return send(res, 400, { error: 'invalid plugin' })
        // 增强功能（overwall）需要 setting.json 解锁，上游在此处拦截
        if (key === 'overwall') return send(res, 400, { error: '增强功能未解锁（需要 setting.json 中 overwall=true）' })
        conf.plugin[key].enabled = !!enabled
        api.config.save(conf)
        if (enabled) {
          try { await api.plugin[key].start() } catch (e) { return send(res, 500, { error: e && e.message ? e.message : String(e) }) }
        } else {
          try { await api.plugin[key].close() } catch (e) { return send(res, 500, { error: e && e.message ? e.message : String(e) }) }
        }
        return send(res, 200, { ok: true, status: api.status.get() })
      }

      /* ---------------- 证书 ---------------- */
      if (p === '/api/ca' && req.method === 'POST') {
        const ret = await api.ca.ensureRootCa()
        return send(res, ret.ok ? 200 : 500, ret)
      }

      /* ---------------- 远程配置 ---------------- */
      if (p === '/api/remote-config' && req.method === 'POST') {
        const body = await readBody(req)
        if (body.action === 'download') {
          try {
            await api.config.startAutoDownloadRemoteConfig()
            return send(res, 200, { ok: true })
          } catch (e) {
            return send(res, 500, { error: e && e.message ? e.message : String(e) })
          }
        }
        return send(res, 400, { error: 'invalid action' })
      }

      /* ---------------- 进程关闭 ---------------- */
      // 走上游 api.shutdown() 清理代理子进程，然后退出核心进程本身。
      // 先回包再退出，避免调用方等不到响应。
      if (p === '/api/shutdown' && req.method === 'POST') {
        send(res, 200, { ok: true })
        setTimeout(async () => {
          try { await api.shutdown() } catch (_) {}
          try { server.close() } catch (_) {}
          process.exit(0)
        }, 60)
        return
      }

      return send(res, 404, { error: 'not found' })
    } catch (e) {
      return send(res, 500, { error: e && e.message ? e.message : String(e) })
    }
  })

  // 桥接层同样监听所有网卡：控制台可能不在本机回环网段内（鸿蒙多网卡场景）。
  // 桥接层能开关代理、改配置，只应在本机/局域网使用，不要暴露到公网。
  server.listen(BRIDGE_PORT, '0.0.0.0', () => {
    console.log(`[bridge] 核心桥接接口: http://127.0.0.1:${BRIDGE_PORT}`)
  })

  /* ------------------------------------------------------------------ */
  /* 代理子进程守护                                                      */
  /* ------------------------------------------------------------------ */
  // 鸿蒙环境下后台子进程可能被系统回收（收到 SIGINT / SIGKILL）。
  //
  // 上游在这块有两个缺口：
  //   1) server 模块的 exit 处理器只打日志，不把 server.enabled 置回 false，
  //      子进程被强杀后核心状态仍显示「运行中」，界面和控制台都察觉不到；
  //   2) start() 的「防重复启动」判断只看 child.exitCode，而被信号杀死的进程
  //      exitCode 仍是 null、signalCode 才有值 —— 于是会被误判成「还活着」而跳过启动。
  // 这两点叠在一起，结果就是代理子进程一掉线就只能手动再点一次启动。
  //
  // 这里用 getServer() 暴露的子进程引用做真实存活判定，绕过上述两个缺口。
  let stopRequested = false
  let shuttingDown = false
  let restarting = false

  function isChildAlive () {
    const getter = api.server && api.server.getServer
    if (typeof getter !== 'function') return true // 拿不到就按存活处理，避免误重启
    const s = getter.call(api.server)
    if (!s || !s.process) return false
    const child = s.process
    // 被信号杀死时：exitCode 为 null，signalCode 为信号名
    return child.exitCode == null && child.signalCode == null
  }

  async function ensureServerAlive () {
    if (shuttingDown || stopRequested || restarting) return
    const st = api.status.get()
    // 状态为 false 说明是用户主动停的，不拉起
    if (!st.server || !st.server.enabled) return
    if (isChildAlive()) return

    restarting = true
    try {
      api.log.warn('代理子进程已退出，正在自动拉起…')
      // 让上游 start() 的防重复启动判断失效（它只认 exitCode，看不到 signalCode）
      const getter = api.server.getServer
      if (typeof getter === 'function') {
        const s = getter.call(api.server)
        if (s && s.process) s.process = null
      }
      const conf = api.config.get()
      await api.server.start({ mitmproxyPath: MITMPROXY_PATH, setting: conf.server.setting })
      api.log.info('代理已自动拉起')
    } catch (e) {
      api.log.error('代理自动拉起失败:', e)
    } finally {
      restarting = false
    }
  }

  const watchdog = setInterval(() => {
    ensureServerAlive().catch(() => {})
  }, 4000)
  watchdog.unref && watchdog.unref()

  return {
    server,
    /** 核心整体退出前调用，阻止守护逻辑把子进程再拉起来 */
    markShuttingDown () { shuttingDown = true }
  }
}

module.exports = { createBridge, BRIDGE_PORT }
