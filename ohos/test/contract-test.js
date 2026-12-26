#!/usr/bin/env node
'use strict'
// 校验 ArkTS HAP 前端调用的每个 HTTP 接口都在 core-bridge.js 中有对应路由，
// 并校验 HAP 工程骨架完整。无需鸿蒙设备或核心运行即可执行：
//   node ohos/test/contract-test.js
const fs = require('node:fs')
const path = require('node:path')

const OHOS = path.resolve(__dirname, '..')
const ETS_DIR = path.join(OHOS, 'hap/entry/src/main/ets')
const BRIDGE = path.join(OHOS, 'core-bridge.js')

function walk (dir) {
  const out = []
  for (const name of fs.readdirSync(dir)) {
    const full = path.join(dir, name)
    if (fs.statSync(full).isDirectory()) out.push(...walk(full))
    else if (full.endsWith('.ets')) out.push(full)
  }
  return out
}

const bridgeSrc = fs.readFileSync(BRIDGE, 'utf8')
const routeRe = /p === '(\/api\/[^']+)' && req\.method === '(GET|POST)'/g
const routes = new Set()
for (const m of bridgeSrc.matchAll(routeRe)) {
  routes.add(`${m[2]} ${m[1]}`)
}

const calls = new Map()
for (const file of walk(ETS_DIR)) {
  const src = fs.readFileSync(file, 'utf8')
  const rel = path.relative(OHOS, file).replace(/\\/g, '/')
  const add = (method, api) => {
    if (!calls.has(`${method} ${api}`)) calls.set(`${method} ${api}`, rel)
  }
  for (const m of src.matchAll(/ApiClient\.(get|post)\('(\/api\/[^']+)'/g)) {
    add(m[1].toUpperCase(), m[2])
  }
  for (const m of src.matchAll(/ApiClient\.patch\(/g)) {
    add('POST', '/api/config/patch')
  }
  for (const m of src.matchAll(/BRIDGE_BASE \+ '(\/api\/[^']+)'/g)) {
    add('GET', m[1])
  }
}

const results = []
function check (name, ok, extra) {
  results.push({ name, ok })
  console.log((ok ? 'PASS  ' : 'FAIL  ') + name + (extra ? '  → ' + extra : ''))
}

check('core-bridge 路由数量 >= 20', routes.size >= 20, `${routes.size} 条`)

let allMatched = true
for (const [key, from] of [...calls.entries()].sort()) {
  const ok = routes.has(key)
  if (!ok) allMatched = false
  check(`接口 ${key}`, ok, from)
}

const required = [
  'hap/AppScope/app.json5',
  'hap/build-profile.json5',
  'hap/hvigorfile.ts',
  'hap/oh-package.json5',
  'hap/entry/build-profile.json5',
  'hap/entry/hvigorfile.ts',
  'hap/entry/src/main/module.json5',
  'hap/entry/src/main/resources/base/profile/main_pages.json',
  'hap/entry/src/main/ets/entryability/EntryAbility.ets',
  'hap/entry/src/main/ets/pages/Index.ets'
]
for (const f of required) {
  check(`HAP 文件 ${f}`, fs.existsSync(path.join(OHOS, f)))
}

const indexSrc = fs.readFileSync(path.join(OHOS, 'hap/entry/src/main/ets/pages/Index.ets'), 'utf8')
check('HAP 使用 @Entry 原生 ArkUI 页面', indexSrc.includes('@Entry') && indexSrc.includes('@Component'))
check('HAP 未使用 WebView / 浏览器端口', !/webview|31182/i.test(walk(ETS_DIR).map((f) => fs.readFileSync(f, 'utf8')).join('\n')))

// ArkTS 源码静态检查：括号配对、无 any / eval
const etsFiles = walk(ETS_DIR)
let syntaxOk = true
for (const file of etsFiles) {
  const src = fs.readFileSync(file, 'utf8')
  const stack = []
  let quote = null
  let escaped = false
  let blockComment = false
  let lineComment = false
  for (let i = 0; i < src.length; i++) {
    const c = src[i]
    const n = src[i + 1]
    if (lineComment) { if (c === '\n') lineComment = false; continue }
    if (blockComment) { if (c === '*' && n === '/') { blockComment = false; i++ } continue }
    if (quote) {
      if (escaped) { escaped = false; continue }
      if (c === '\\') { escaped = true; continue }
      if (c === quote) quote = null
      continue
    }
    if (c === '/' && n === '/') { lineComment = true; i++; continue }
    if (c === '/' && n === '*') { blockComment = true; i++; continue }
    if (c === "'" || c === '"' || c === '`') { quote = c; continue }
    if ('([{'.includes(c)) stack.push(c)
    if (')]}'.includes(c)) {
      const expected = { ')': '(', ']': '[', '}': '{' }[c]
      if (stack.pop() !== expected) { syntaxOk = false; break }
    }
  }
  if (stack.length || /:\s*any\b|\beval\(/.test(src)) syntaxOk = false
}
check(`ArkTS 源码括号配对与无禁用语法（${etsFiles.length} 个文件）`, syntaxOk)

// HAP 工程 JSON5 配置合法性
const configs = [
  'hap/AppScope/app.json5',
  'hap/AppScope/resources/base/element/string.json',
  'hap/build-profile.json5',
  'hap/hvigor/hvigor-config.json5',
  'hap/oh-package.json5',
  'hap/entry/build-profile.json5',
  'hap/entry/oh-package.json5',
  'hap/entry/src/main/module.json5',
  'hap/entry/src/main/resources/base/profile/main_pages.json',
  'hap/entry/src/main/resources/base/element/string.json',
  'hap/entry/src/main/resources/base/element/color.json'
]
let configOk = true
for (const f of configs) {
  try { JSON.parse(fs.readFileSync(path.join(OHOS, f), 'utf8')) } catch (_) { configOk = false }
}
check(`HAP 工程配置 JSON 合法（${configs.length} 个文件）`, configOk)

const failed = results.filter((r) => !r.ok)
console.log(`\n结果：${results.length - failed.length}/${results.length} 通过`)
process.exit(failed.length ? 1 : 0)
