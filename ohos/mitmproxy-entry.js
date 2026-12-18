'use strict'
// DevSidecar 真正被 fork 的代理子进程入口（对应 GUI 的 src/bridge/mitmproxy.js）。
// 这里改成 CommonJS，便于在鸿蒙环境下通过 NODE_PATH 解析依赖。
const fs = require('node:fs')
const path = require('node:path')
const server = require('@blue-frontier/mitmproxy')
const jsonApi = require('@blue-frontier/mitmproxy/src/json')
const log = require('@blue-frontier/mitmproxy/src/utils/util.log.server')

const configPath = process.argv[2]
if (!configPath) {
  console.error('缺少 running.json 路径')
  process.exit(1)
}

let config
try {
  config = jsonApi.parse(fs.readFileSync(configPath).toString())
} catch (e) {
  log.error('解析 running.json 失败:', e)
  config = {}
}

if (!config.setting) config.setting = {}
config.setting.rootDir = process.env.DS_EXTRA_PATH
  ? path.dirname(process.env.DS_EXTRA_PATH)
  : path.join(__dirname, '../../packages/gui')

log.info('start mitmproxy (ohos core runner), configPath:', configPath)
server.start(config)
