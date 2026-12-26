#!/usr/bin/env node
'use strict'
// 核心桥接层：把上游 ds-core 的 api 原样暴露给鸿蒙 HAP 前端。
// 所有写操作都走上游自己的 config-api / server 模块，不另造一套语义。
// 监听所有网卡（鸿蒙多网卡场景），HAP 前端通过 127.0.0.1:31183 访问。
// 原先由 gui/server.js（31182）提供的本地状态、证书信任检测、测速、日志等
// 接口已合并到这里，HAP 只需对接一个后端，不再需要浏览器与中间转发层。
const http = require('node:http')
const fs = require('node:fs')
const path = require('node:path')
const { execFile, spawn } = require('node:child_process')

const BRIDGE_PORT = 31183
const ROOT = path.resolve(__dirname)
const START_SH = path.join(ROOT, 'start.sh')

function createBridge (ds, ctx) {
  const { api, status } = ds
  const { DATA_DIR, MITMPROXY_PATH } = ctx
  const CORE_PID_FILE = path.join(DATA_DIR, 'core.pid')
  const DS_DIR = path.join(DATA_DIR, '.dev-sidecar')
  const LOG_FILE = path.join(DS_DIR, 'logs/server.log')
  const CERT_FILE = path.join(DS_DIR, 'dev-sidecar.ca.crt')
  const PROXY = 'http://127.0.0.1:31181'

  // 缓存最近一次 traffic 事件，供前端轮询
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

  /* ------------------------------------------------------------------ */
  /* 本地状态（原 gui/server.js）                                         */
  /* ------------------------------------------------------------------ */

  function pidAlive (pid) {
    if (!pid) return false
    try { process.kill(pid, 0); return true } catch (_) { return false }
  }

  function readPid (file) {
    try { return Number(fs.readFileSync(file, 'utf8').trim()) || null } catch (_) { return null }
  }

  function localStatus () {
    let pid = readPid(path.join(DATA_DIR, 'dev-sidecar.pid'))
    let alive = false
    if (pid) { try { process.kill(pid, 0); alive = true } catch (_) {} }
    let started = null
    if (alive && pid) {
      try {
        const st = fs.readFileSync(`/proc/${pid}/stat`, 'utf8').trim().split(/\s+/)
        const ticks = Number(st[21]) / 100
        const boot = Number(fs.readFileSync('/proc/uptime', 'utf8').split(' ')[0])
        started = new Date(Date.now() - (boot - ticks) * 1000).toISOString()
      } catch (_) {}
    }
    return {
      alive, pid, proxy: PROXY, port: 31181,
      cert: fs.existsSync(CERT_FILE),
      certPath: CERT_FILE,
      started,
      now: new Date().toISOString()
    }
  }

  /* ------------------------------------------------------------------ */
  /* 测速与根证书信任检测（原 gui/server.js）                             */
  /* ------------------------------------------------------------------ */

  function testTarget (target) {
    return new Promise((resolve) => {
      execFile('curl', ['-x', PROXY, '-k', '-sS', '-o', '/dev/null',
        '-w', '%{http_code}|%{time_total}|%{size_download}', '--max-time', '45', target],
      { timeout: 50000 }, (err, stdout, stderr) => {
        const parts = (stdout || '').trim().split('|')
        resolve({
          url: target,
          ok: !err && parts[0] === '200',
          code: Number(parts[0]) || 0,
          time: Number(parts[1]) || 0,
          size: Number(parts[2]) || 0,
          error: err ? String(stderr || err.message).trim().slice(0, 300) : ''
        })
      })
    })
  }

  // A. 不带 --cacert 走代理访问 https —— 校验系统信任库认不认这个 CA。
  // B. 带 --cacert 走代理访问 https —— 校验代理自身的 MITM 拦截是否正常。
  // 早期版本用 --cacert 一步判两件事，会把「代理正常但系统没装证书」
  // 误报成「已信任」，故两步分开做。
  function probeCurl (args, timeoutMs) {
    return new Promise((resolve) => {
      execFile('curl', args, { timeout: timeoutMs }, (err, stdout, stderr) => {
        const code = Number((String(stdout || '').trim()) || 0)
        const msg = String(stderr || (err && err.message) || '').trim()
        resolve({ ok: !err && code > 0, code, msg })
      })
    })
  }

  const PROBE_URL = 'https://github.com/robots.txt'

  async function checkCaTrust () {
    const out = {
      certPath: CERT_FILE,
      exists: fs.existsSync(CERT_FILE),
      trusted: null,
      proxyOk: null,
      detail: ''
    }
    if (!out.exists) {
      out.detail = '根证书尚未生成，请先启动核心代理'
      return out
    }

    const sysRes = await probeCurl([
      '-x', PROXY, '-sS', '-o', '/dev/null', '-w', '%{http_code}',
      '--max-time', '15', PROBE_URL
    ], 20000)

    const mitmRes = await probeCurl([
      '-x', PROXY, '--cacert', CERT_FILE, '-sS', '-o', '/dev/null', '-w', '%{http_code}',
      '--max-time', '15', PROBE_URL
    ], 20000)

    out.proxyOk = mitmRes.ok
    out.trusted = sysRes.ok

    if (sysRes.ok) {
      out.detail = '根证书已被系统信任，HTTPS 拦截可用'
    } else if (/unknown ca|unable to get local issuer certificate|certificate verify failed|self[- ]signed certificate/i.test(sysRes.msg)) {
      out.detail = '系统还不信任本根证书，HTTPS 站点会报「unknown ca」。请下载证书并手动安装到系统信任库'
    } else if (!mitmRes.ok) {
      out.detail = '代理链路本身未通过检测：' + (mitmRes.msg.slice(0, 200) || ('HTTP ' + mitmRes.code))
    } else {
      out.detail = '检测未通过：' + (sysRes.msg.slice(0, 200) || ('HTTP ' + sysRes.code))
    }
    return out
  }

  /* ------------------------------------------------------------------ */
  /* 进程控制（原 gui/server.js）                                         */
  /* ------------------------------------------------------------------ */

  function bridgeShutdown (ms) {
    return new Promise((resolve) => {
      const req = http.request(
        `http://127.0.0.1:${BRIDGE_PORT}/api/shutdown`,
        { method: 'POST', headers: { 'Content-Type': 'application/json' } },
        (res) => { res.resume(); res.on('end', resolve) }
      )
      req.setTimeout(ms || 1500, () => { try { req.destroy() } catch (_) {} })
      req.on('error', resolve)
      req.end('{}')
    })
  }

  async function cleanupOrphanMitmproxy () {
    await new Promise((resolve) => {
      execFile('pkill', ['-f', 'dev-sidecar/ohos/mitmproxy-entry.js'], () => resolve())
    })
  }

  const server = http.createServer(async (req, res) => {
    let url
    try { url = new URL(req.url, `http://127.0.0.1:${BRIDGE_PORT}`) } catch (_) { return send(res, 400, { error: 'bad url' }) }
    const p = url.pathname
    try {
      /* ---------------- 只读接口 ---------------- */
      if (p === '/api/status' && req.method === 'GET') {
        return send(res, 200, {
          local: localStatus(),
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

      // 停止代理服务，核心进程保留，随时可再启动
      if (p === '/api/stop' && req.method === 'POST') {
        const body = await bridgeInternal('POST', '/api/server', { action: 'stop' })
        await cleanupOrphanMitmproxy()
        return send(res, 200, { ok: true, message: '代理服务已停止', core: body })
      }

      // 重启整个应用（start.sh 负责停旧实例、清理软链与配置、拉起新核心）
      if (p === '/api/restart' && req.method === 'POST') {
        markShuttingDown()
        const child = spawn('sh', [START_SH], { detached: true, stdio: 'ignore', cwd: ROOT })
        child.unref()
        return send(res, 200, { ok: true, message: '已触发重启，约 3 秒后生效' })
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

      // 下载根证书（HAP 通过此接口保存证书到沙箱后引导安装）
      if (p === '/api/cert' && req.method === 'GET') {
        if (!fs.existsSync(CERT_FILE)) return send(res, 404, { error: '证书尚未生成' })
        res.writeHead(200, {
          'Content-Type': 'application/x-x509-ca-cert',
          'Content-Disposition': 'attachment; filename="dev-sidecar.ca.crt"',
          'Cache-Control': 'no-store'
        })
        return res.end(fs.readFileSync(CERT_FILE))
      }

      if (p === '/api/ca-trust' && req.method === 'GET') {
        const r = await checkCaTrust()
        return send(res, 200, r)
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

      /* ---------------- 通用测速（网络检测插件） ---------------- */
      if (p === '/api/test' && req.method === 'POST') {
        const body = await readBody(req)
        const targets = Array.isArray(body.urls) && body.urls.length ? body.urls
          : ['https://registry.npmmirror.com/vue', 'https://raw.githubusercontent.com/docmirror/dev-sidecar/master/README.md', 'https://github.com/docmirror/dev-sidecar']
        const safe = targets.filter((u) => /^https?:\/\//.test(u)).slice(0, 8)
        const results = []
        for (const u of safe) results.push(await testTarget(u))
        return send(res, 200, { results })
      }

      /* ---------------- 日志 ---------------- */
      if (p === '/api/logs' && req.method === 'GET') {
        let logs = ''
        try { logs = fs.readFileSync(LOG_FILE, 'utf8').split('\n').slice(-160).join('\n') } catch (_) {}
        return send(res, 200, { logs })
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

      // 退出并关闭全部服务：清理代理子进程（含桥接），释放 31181/31183
      if (p === '/api/quit' && req.method === 'POST') {
        send(res, 200, { ok: true, message: '正在停止全部服务' })
        setTimeout(async () => {
          markShuttingDown()
          try { await bridgeShutdown(1200) } catch (_) {}
          const pids = [readPid(path.join(DATA_DIR, 'dev-sidecar.pid')), readPid(CORE_PID_FILE)]
          for (const pid of pids) {
            if (!pid || pid === process.pid || !pidAlive(pid)) continue
            try { process.kill(pid, 'SIGTERM') } catch (_) {}
          }
          await new Promise((r) => setTimeout(r, 500))
          for (const pid of pids) {
            if (!pid || pid === process.pid || !pidAlive(pid)) continue
            try { process.kill(pid, 'SIGKILL') } catch (_) {}
          }
          await cleanupOrphanMitmproxy()
          try { server.close() } catch (_) {}
          setTimeout(() => process.exit(0), 400)
        }, 200)
        return
      }

      return send(res, 404, { error: 'not found' })
    } catch (e) {
      return send(res, 500, { error: e && e.message ? e.message : String(e) })
    }
  })

  // 发给桥接层自己的内部请求（用于 /api/stop 复用 /api/server 语义）
  function bridgeInternal (method, pathname, body) {
    return new Promise((resolve) => {
      const data = body == null ? null : JSON.stringify(body)
      const req = http.request(
        `http://127.0.0.1:${BRIDGE_PORT}${pathname}`,
        {
          method,
          headers: data
            ? { 'Content-Type': 'application/json', 'Content-Length': Buffer.byteLength(data) }
            : {}
        },
        (res) => {
          let b = ''
          res.on('data', (c) => { b += c })
          res.on('end', () => {
            try { resolve(b ? JSON.parse(b) : {}) } catch (_) { resolve({}) }
          })
        }
      )
      req.on('error', () => resolve({}))
      if (data) req.write(data)
      req.end()
    })
  }

  // 桥接层同样监听所有网卡：鸿蒙 PC 上 HAP 与核心可能不在同回环网段。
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

  function markShuttingDown () { shuttingDown = true }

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
    markShuttingDown
  }
}

module.exports = { createBridge, BRIDGE_PORT }
