#!/usr/bin/env node
'use strict'

const path = require('node:path')
const fs = require('node:fs')
const Module = require('node:module')

const ROOT = __dirname
// 核心包通过软链引用，Node 会按真实路径解析依赖；显式加入本项目 node_modules。
process.env.NODE_PATH = path.join(ROOT, 'node_modules')
Module._initPaths()
const REPO = path.resolve(ROOT, '..')
const MITMPROXY_PATH = path.join(ROOT, 'mitmproxy-entry.js')

// DevSidecar 核心会在启动时读取/生成 CA、日志等文件。
// 鸿蒙的可写目录放在 runner 旁边的 .data，避免落到不可写位置。
const DATA_DIR = path.join(ROOT, '.data')
fs.mkdirSync(DATA_DIR, { recursive: true })
// 写入 PID，供 start.sh 下次启动时清理旧实例，避免端口被残留进程占用
const PID_FILE = path.join(DATA_DIR, 'dev-sidecar.pid')
fs.writeFileSync(PID_FILE, String(process.pid))
process.on('exit', () => {
  try { fs.unlinkSync(PID_FILE) } catch {}
})
process.env.USER_BASE_PATH = DATA_DIR
process.env.HOME = DATA_DIR

const ds = require('@blue-frontier/dev-sidecar')
const { api, status } = ds
const { sanitizeIntercepts } = require('./intercept-null-fix')

// 上游 defaultConfig.app.mode 的值（packages/core/src/config/index.js）。
// app.mode 缺失时用它兜底 —— 不能用 'safe'：
// 上游合并配置时会对 null 值调用 deleteNullItems，若用户配置里写着 app.mode: null，
// 合并后 app.mode 会被整条删掉（连默认值一起），此时若兜底成 safe 就会关掉请求拦截，
// 代理退化成「不拦截直连」，被墙站点直接不通。这里与上游默认值保持一致。
const DEFAULT_MODE = 'default'

/**
 * 读取用户配置里显式写过的 server.host。
 *
 * 上游 save() 用 doDiff(默认+远程, 新配置) 只把「差异」写进 config.json，
 * 所以用户显式设置过的值会落盘、并在下次启动时读得回来。
 * 这里用它判断「用户是否主动指定过绑定地址」——没有才用移植层的默认值。
 */
function readUserHost () {
  try {
    const userCfgPath = path.join(DATA_DIR, '.dev-sidecar', 'config.json')
    const userCfg = JSON.parse(fs.readFileSync(userCfgPath, 'utf8'))
    const host = userCfg && userCfg.server && userCfg.server.host
    return typeof host === 'string' && host ? host : null
  } catch (_) {
    return null
  }
}

/**
 * 按模式写入拦截/测速/增强开关，语义与上游 GUI 的 applyMode 完全一致
 * （见 packages/gui/src/view/pages/index.vue）：
 *   safe   —— 关闭拦截、开启测速、关闭增强
 *   default—— 开启拦截、开启测速、关闭增强
 *   ow     —— 开启拦截、关闭测速、开启增强（需 setting.json 里 overwall=true）
 * 增强功能(overwall)始终关闭：该模式需要 setting.json 解锁，属于用户显式授权的动作，
 * 鸿蒙移植版不主动开启。
 */
function applyModeSemantics (conf) {
  const mode = (conf.app && conf.app.mode) || DEFAULT_MODE
  conf.app.mode = mode
  conf.server.intercept.enabled = mode !== 'safe'
  conf.server.dns.speedTest.enabled = true
  if (conf.plugin && conf.plugin.overwall) {
    conf.plugin.overwall.enabled = false
  }
  return conf
}

function configure () {
  // 必须先 reload：核心的 configTarget 初始值只是 defaultConfig，
  // 用户配置（config.json）与远程配置只有在 reload() 时才会合并进来。
  // 上游 GUI 在 created() 里也是先 await reloadConfig() 再读配置，
  // 这里保持同样的顺序，否则 config.json 里的设置（模式、DNS 映射、拦截规则等）全部不生效。
  try {
    api.config.reload()
  } catch (e) {
    api.log.warn('加载用户配置失败，使用默认配置:', e && e.message)
  }

  const conf = api.config.get()
  conf.server.enabled = true
  // 代理端口的绑定地址（上游原生配置项 server.host，默认 127.0.0.1）。
  //
  // 鸿蒙 PC 是多网卡设备（wlan0 / 热点 / P2P 各占一个网段），
  // 浏览器与被代理的应用不一定都走回环网段，只绑 127.0.0.1 会连不上代理。
  // 默认放开到 0.0.0.0，让各网卡上的客户端都能使用代理；
  // 若用户在 config.json 里显式写过 server.host，则尊重用户的选择。
  if (!readUserHost()) {
    conf.server.host = '0.0.0.0'
  }
  // 系统代理由用户手动设置，核心不调用 sysproxy（该包无 arm64/ohos 二进制）
  conf.proxy.enabled = false
  conf.proxy.setEnv = false
  conf.proxy.setCaBundle = false

  // 模式语义（见 applyModeSemantics）。
  //
  // 这里必须落盘，不能只在内存里改：
  // 上游合并配置的顺序是「默认 → 远程 → 用户」，而默认配置里
  // server.intercept.enabled 是 false。若只在内存里打开拦截，
  // 之后任何一次 config.reload()（远程配置下载成功就会触发）都会把它重新覆盖回 false，
  // 代理退化成「不拦截直连」，被墙站点随即不通。
  // 落盘后 reload 依然读得到，开关不会被冲掉 —— 与上游 GUI 在 modeChange 里
  // 「applyMode + save + restart」的做法一致。
  applyModeSemantics(conf)
  // 剔除值为 null 的拦截规则（见 intercept-null-fix.js）。
  // 上游只在 matchHostname 一路清洗，buildIntercepts 这一路漏了，
  // 遇到 intercepts[host][path] === null 时下游读 null.script 会崩。
  // 在配置进入核心之前清掉，上游代码保持零改动。
  sanitizeIntercepts(conf)
  // 日志落到应用目录，方便排障
  conf.app.logFileSavePath = path.join(DATA_DIR, 'logs')
  conf.app.logDisabled = false
  try {
    const saved = api.config.save(conf)
    // save() 会用差异配置重建内存配置，这里要拿回新的对象引用
    if (saved && saved.allConfig) {
      saved.allConfig.app.logFileSavePath = conf.app.logFileSavePath
      saved.allConfig.app.logDisabled = false
      return saved.allConfig
    }
  } catch (e) {
    api.log.warn('保存模式设置失败，仅在内存生效:', e && e.message)
  }
  // 其余插件（NPM/Git/PIP/Xget 等）默认都是 enabled:false，与上游一致，
  // 不在这里强制关闭，用户可在控制台里按需单独开启（它们只改配置文件，不依赖原生模块）。
  return conf
}

async function main () {
  const conf = configure()
  api.log.info('DevSidecar OHOS core starting, port =', conf.server.port)

  await api.startup({ mitmproxyPath: MITMPROXY_PATH, setting: conf.server.setting })

  api.event.register('status', (payload) => {
    api.log.info('status:', payload && payload.key, payload && payload.value)
  })

  // 远程配置提供 GitHub/NPM 等加速规则，启动后异步拉取一次。
  if (conf.app && conf.app.remoteConfig && conf.app.remoteConfig.enabled) {
    api.config.startAutoDownloadRemoteConfig()
      .then(() => {
        // 下载成功会触发 config.reload()，内存配置被整体重建。
        // 这里重新应用一次模式语义并落盘，确保拦截开关不会被重置回默认值。
        try {
          const cur = api.config.get()
          applyModeSemantics(cur)
          sanitizeIntercepts(cur)
          const saved = api.config.save(cur)
          api.log.info('远程配置已应用，当前模式:', (saved.allConfig || cur).app.mode)
        } catch (e) {
          api.log.warn('重新应用模式语义失败:', e && e.message)
        }
      })
      .catch((e) => {
        api.log.warn('remote config auto download failed:', e && e.message)
      })
  }

  const s = api.status.get()
  api.log.info('started. server.enabled =', s.server && s.server.enabled, ', proxy.enabled =', s.proxy && s.proxy.enabled)
  api.log.info('请在本机网络/应用代理中设置 HTTP 与 HTTPS 代理为 127.0.0.1:' + conf.server.port)
  api.log.info('根证书位置:', conf.server.setting.rootCaFile.certPath)

  // 核心桥接层：把上游 api 暴露给本地控制台，让 GUI 用同一套语义操作
  let bridge = null

  const shutdown = async (sig) => {
    api.log.info('received', sig, ', shutting down...')
    try {
      // 通知桥接层：整体退出期间不要再把代理子进程拉起来
      if (bridge && typeof bridge.markShuttingDown === 'function') bridge.markShuttingDown()
      await api.shutdown()
    } catch (e) {
      api.log.error('shutdown failed:', e)
    }
    process.exit(0)
  }
  process.on('SIGINT', () => shutdown('SIGINT'))
  process.on('SIGTERM', () => shutdown('SIGTERM'))

  try {
    const { createBridge } = require('./core-bridge')
    bridge = createBridge(ds, { DATA_DIR, MITMPROXY_PATH })
  } catch (e) {
    api.log.error('启动核心桥接层失败:', e)
  }
}

main().catch((e) => {
  console.error('启动失败:', e)
  process.exit(1)
})
