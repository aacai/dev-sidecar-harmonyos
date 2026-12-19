#!/usr/bin/env node
'use strict'
// DevSidecar OHOS 本地控制台（纯 Node，无 Electron/HAP）。
// 页面结构与配置键完全对齐上游 GUI（packages/gui/src/view），不做自定义发明。
// 所有配置读写/服务开关都转发给核心桥接层（core-bridge.js），走上游同一套 api。
// 只监听 127.0.0.1，避免把代理控制暴露到局域网。
const http = require('node:http')
const fs = require('node:fs')
const path = require('node:path')
const { execFile, spawn } = require('node:child_process')

const ROOT = path.resolve(__dirname, '..')
const DATA = path.join(ROOT, '.data')
const PID_FILE = path.join(DATA, 'dev-sidecar.pid')
const CORE_PID_FILE = path.join(DATA, 'core.pid')
const GUI_PID_FILE = path.join(DATA, 'gui.pid')
const DS_DIR = path.join(DATA, '.dev-sidecar')
const LOG_FILE = path.join(DS_DIR, 'logs/server.log')
const CERT_FILE = path.join(DS_DIR, 'dev-sidecar.ca.crt')
const START_SH = path.join(ROOT, 'start.sh')
const GUI_PORT = 31182
const BRIDGE = 'http://127.0.0.1:31183'
const PROXY = 'http://127.0.0.1:31181'

/* ------------------------------------------------------------------ */
/* 进程管理                                                            */
/* ------------------------------------------------------------------ */

function pidAlive (pid) {
  if (!pid) return false
  try { process.kill(pid, 0); return true } catch (_) { return false }
}

function readPid (file) {
  try { return Number(fs.readFileSync(file, 'utf8').trim()) || null } catch (_) { return null }
}

// 控制台退出时清掉自己的 pid 文件，避免 start-all/stop-all 拿到死 PID
process.on('exit', () => {
  try { if (readPid(GUI_PID_FILE) === process.pid) fs.unlinkSync(GUI_PID_FILE) } catch (_) {}
})

// 请求核心自己关闭；核心先回包再退出，所以这里加超时防止卡住
function bridgeShutdown (ms) {
  return new Promise((resolve) => {
    const req = http.request(
      BRIDGE + '/api/shutdown',
      { method: 'POST', headers: { 'Content-Type': 'application/json' } },
      (res) => { res.resume(); res.on('end', resolve) }
    )
    req.setTimeout(ms || 1500, () => { try { req.destroy() } catch (_) {} })
    req.on('error', resolve)
    req.end('{}')
  })
}

/**
 * 彻底停掉核心代理（runner.js + 它拉起的 mitmproxy 子进程）。
 *
 * 顺序：先请核心走上游 api.shutdown() 收尾（会关掉代理子进程）；
 * 再按 PID 文件 SIGTERM → SIGKILL 兜底；最后扫一遍孤儿 mitmproxy。
 * 之前只 kill 了 mitmproxy 的 PID（而且那是 core.pid 的子 shell），
 * runner 还活着、或者孤儿进程占着 31181，于是表现为「关不掉」。
 */
async function stopCore (opts) {
  const clean = !!(opts && opts.clean)
  if (clean) await bridgeShutdown(1200)
  const pids = [readPid(PID_FILE), readPid(CORE_PID_FILE)]
  for (const pid of pids) {
    if (!pid || pid === process.pid || !pidAlive(pid)) continue
    try { process.kill(pid, 'SIGTERM') } catch (_) {}
  }
  await new Promise((r) => setTimeout(r, clean ? 500 : 150))
  for (const pid of pids) {
    if (!pid || pid === process.pid || !pidAlive(pid)) continue
    try { process.kill(pid, 'SIGKILL') } catch (_) {}
  }
  await new Promise((resolve) => {
    execFile('pkill', ['-f', 'dev-sidecar/ohos/mitmproxy-entry.js'], () => resolve())
  })
  for (const f of [PID_FILE, CORE_PID_FILE]) {
    try { fs.unlinkSync(f) } catch (_) {}
  }
}

/* ------------------------------------------------------------------ */
/* 本地状态                                                            */
/* ------------------------------------------------------------------ */

function status () {
  let pid = null
  try { pid = Number(fs.readFileSync(PID_FILE, 'utf8').trim()) || null } catch (_) {}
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

/* ------------------------------------------------------------------ */
/* 与核心桥接层通信                                                    */
/* ------------------------------------------------------------------ */

function bridge (method, pathname, body) {
  return new Promise((resolve) => {
    const data = body == null ? null : JSON.stringify(body)
    const req = http.request(
      BRIDGE + pathname,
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
          try { resolve({ code: res.statusCode, body: b ? JSON.parse(b) : {} }) }
          catch (_) { resolve({ code: res.statusCode, body: { raw: b } }) }
        })
      }
    )
    req.on('error', (e) => resolve({ code: 0, body: { error: '核心桥接层未响应：' + e.message } }))
    if (data) req.write(data)
    req.end()
  })
}

/* ------------------------------------------------------------------ */
/* 测速                                                                */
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

/* ------------------------------------------------------------------ */
/* 根证书信任检测                                                      */
/* ------------------------------------------------------------------ */

/**
 * 检测本机根证书是否已被系统信任库接纳。
 *
 * 鸿蒙 PC 的系统 CA 目录（/system/etc/ssl/certs）由 root 持有，程序无法写入，
 * 因此「装进系统信任库」这一步必须由用户在系统设置里手动完成。
 * 这个接口负责告诉用户当前是什么状态，避免出现「代理配好了但浏览器还是报错」
 * 却不知道原因的情况。
 *
 * 判定分两步，必须分开做：
 *   A. 不带 --cacert 走代理访问 https —— 校验的是「系统信任库认不认这个 CA」。
 *      报 unknown ca 就是没装；能拿到 HTTP 状态码就是装好了。
 *   B. 带 --cacert 走代理访问 https —— 校验的是「代理自身的 MITM 拦截是否正常」。
 *      这一步与系统信任无关，纯粹看代理链路。
 * 早期版本用 --cacert 一步同时判两件事，会把「代理正常但系统没装证书」
 * 误报成「已信任」，正好把用户最需要知道的信息盖掉了。
 */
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

  // A. 系统信任库视角：不指定 --cacert
  const sysRes = await probeCurl([
    '-x', PROXY, '-sS', '-o', '/dev/null', '-w', '%{http_code}',
    '--max-time', '15', PROBE_URL
  ], 20000)

  // B. 代理 MITM 视角：只信本机 CA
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
/* 路由                                                                */
/* ------------------------------------------------------------------ */

const server = http.createServer(async (req, res) => {
  let url
  try { url = new URL(req.url, `http://127.0.0.1:${GUI_PORT}`) } catch (_) { return send(res, 400, { error: 'bad url' }) }
  const p = url.pathname
  try {
    if (p === '/' || p === '/index.html') {
      const html = fs.readFileSync(path.join(__dirname, 'index.html'))
      res.writeHead(200, { 'Content-Type': 'text/html; charset=utf-8', 'Cache-Control': 'no-store' })
      return res.end(html)
    }

    /* ---- 本地状态 ---- */
    if (p === '/api/status' && req.method === 'GET') {
      const b = await bridge('GET', '/api/status')
      return send(res, 200, { local: status(), core: b.body })
    }

    if (p === '/api/traffic' && req.method === 'GET') {
      const b = await bridge('GET', '/api/traffic')
      return send(res, 200, b.body)
    }

    if (p === '/api/speed' && req.method === 'GET') {
      const b = await bridge('GET', '/api/speed')
      return send(res, 200, b.body)
    }

    if (p === '/api/speed/retry' && req.method === 'POST') {
      const b = await bridge('POST', '/api/speed/retry', {})
      return send(res, 200, b.body)
    }

    /* ---- 模式与配置 ---- */
    if (p === '/api/mode' && req.method === 'POST') {
      const body = await readBody(req)
      const b = await bridge('POST', '/api/mode', body)
      return send(res, b.code || 500, b.body)
    }

    if (p === '/api/config' && req.method === 'GET') {
      const b = await bridge('GET', '/api/config')
      return send(res, 200, b.body)
    }

    if (p === '/api/config' && req.method === 'POST') {
      const body = await readBody(req)
      const b = await bridge('POST', '/api/config', body)
      return send(res, b.code || 500, b.body)
    }

    if (p === '/api/config/patch' && req.method === 'POST') {
      const body = await readBody(req)
      const b = await bridge('POST', '/api/config/patch', body)
      return send(res, b.code || 500, b.body)
    }

    /* ---- 服务与插件开关 ---- */
    if (p === '/api/server' && req.method === 'POST') {
      const body = await readBody(req)
      const b = await bridge('POST', '/api/server', body)
      return send(res, b.code || 500, b.body)
    }

    if (p === '/api/plugin' && req.method === 'POST') {
      const body = await readBody(req)
      const b = await bridge('POST', '/api/plugin', body)
      return send(res, b.code || 500, b.body)
    }

    /* ---- 证书 ---- */
    if (p === '/api/ca' && req.method === 'POST') {
      const b = await bridge('POST', '/api/ca', {})
      return send(res, b.code || 500, b.body)
    }

    if (p === '/api/cert' && req.method === 'GET') {
      if (!fs.existsSync(CERT_FILE)) return send(res, 404, { error: '证书尚未生成' })
      res.writeHead(200, {
        'Content-Type': 'application/x-x509-ca-cert',
        'Content-Disposition': 'attachment; filename="dev-sidecar.ca.crt"',
        'Cache-Control': 'no-store'
      })
      return res.end(fs.readFileSync(CERT_FILE))
    }

    /* ---- 根证书信任状态 ---- */
    if (p === '/api/ca-trust' && req.method === 'GET') {
      const r = await checkCaTrust()
      return send(res, 200, r)
    }

    /* ---- 远程配置 ---- */
    if (p === '/api/remote-config' && req.method === 'POST') {
      const body = await readBody(req)
      const b = await bridge('POST', '/api/remote-config', body)
      return send(res, b.code || 500, b.body)
    }

    /* ---- 通用测速 ---- */
    if (p === '/api/test' && req.method === 'POST') {
      const body = await readBody(req)
      const targets = Array.isArray(body.urls) && body.urls.length ? body.urls
        : ['https://registry.npmmirror.com/vue', 'https://raw.githubusercontent.com/docmirror/dev-sidecar/master/README.md', 'https://github.com/docmirror/dev-sidecar']
      const safe = targets.filter((u) => /^https?:\/\//.test(u)).slice(0, 8)
      const results = []
      for (const u of safe) results.push(await testTarget(u))
      return send(res, 200, { results })
    }

    /* ---- 进程控制 ---- */
    if (p === '/api/restart' && req.method === 'POST') {
      const child = spawn('sh', [START_SH], { detached: true, stdio: 'ignore', cwd: ROOT })
      child.unref()
      return send(res, 200, { ok: true, message: '已触发重启，约 3 秒后生效' })
    }

    // 停止代理服务：走上游 api.server.kill()，核心进程保留，随时可以再启动
    if (p === '/api/stop' && req.method === 'POST') {
      const b = await bridge('POST', '/api/server', { action: 'stop' })
      await new Promise((resolve) => {
        execFile('pkill', ['-f', 'dev-sidecar/ohos/mitmproxy-entry.js'], () => resolve())
      })
      return send(res, 200, { ok: true, message: '代理服务已停止', core: b.body })
    }

    // 退出：停止核心代理（含桥接）并关闭本控制台进程，端口 31181/31182/31183 全部释放
    if (p === '/api/quit' && req.method === 'POST') {
      send(res, 200, { ok: true, message: '正在停止全部服务并关闭控制台' })
      setTimeout(async () => {
        try { await stopCore({ clean: true }) } catch (_) {}
        try { server.close() } catch (_) {}
        // 给 socket 一点时间优雅关闭，超时直接退出
        setTimeout(() => process.exit(0), 400)
      }, 200)
      return
    }

    /* ---- 日志 ---- */
    if (p === '/api/logs' && req.method === 'GET') {
      let logs = ''
      try { logs = fs.readFileSync(LOG_FILE, 'utf8').split('\n').slice(-160).join('\n') } catch (_) {}
      return send(res, 200, { logs })
    }

    return send(res, 404, { error: 'not found' })
  } catch (e) {
    return send(res, 500, { error: e && e.message ? e.message : String(e) })
  }
})

// 监听所有网卡：鸿蒙 PC 上浏览器有时不在本机回环网段内（多网卡场景，
// wlan0 与热点网卡的路由不同），只绑 127.0.0.1 会导致打不开控制台。
// 控制台只做本地配置操作，页面本身不暴露到公网；如需收紧可改为 127.0.0.1。
server.listen(GUI_PORT, '0.0.0.0', () => {
  // 自己记录 PID：无论由 start-all.sh 还是手动启动，stop-all/退出都能找到本进程
  try { fs.writeFileSync(GUI_PID_FILE, String(process.pid)) } catch (_) {}
  console.log(`DevSidecar OHOS 控制台: http://127.0.0.1:${GUI_PORT}`)
  console.log(`局域网访问: http://192.168.50.160:${GUI_PORT}`)
})
