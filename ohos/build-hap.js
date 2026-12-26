#!/usr/bin/env node
'use strict'
// 跨平台构建鸿蒙 HAP：自动发现 hvigorw / hdc，按需补齐用户目录 .npmrc，
// 然后调用 hvigor assembleHap。不写死任何安装路径，供 VSCode tasks 与命令行共用。
//
// 用法：
//   node ohos/build-hap.js             # 构建 HAP
//   node ohos/build-hap.js --install   # 构建后通过 hdc 安装到已连接设备
//   node ohos/build-hap.js --clean     # 清理构建产物
//
// 发现顺序：显式环境变量 → PATH → 常见安装根目录（通配符匹配版本目录）。
const fs = require('node:fs')
const os = require('node:os')
const path = require('node:path')
const { spawnSync } = require('node:child_process')

const OHOS = __dirname
const HAP_DIR = path.join(OHOS, 'hap')
const BUILD_DIR = path.join(HAP_DIR, 'entry', 'build')
const IS_WIN = process.platform === 'win32'
const EXE = IS_WIN ? '.exe' : ''
const BAT = IS_WIN ? '.bat' : ''
const HVIGORW = 'hvigorw' + BAT
const HDC = 'hdc' + EXE

function wildcardToRegExp (pattern) {
  const escaped = pattern.replace(/[.+^${}()|[\]\\]/g, '\\$&').replace(/\*/g, '.*')
  return new RegExp('^' + escaped + '$', 'i')
}

function isFile (p) {
  try { return fs.statSync(p).isFile() } catch (_) { return false }
}

function isDir (p) {
  try { return fs.statSync(p).isDirectory() } catch (_) { return false }
}

function unique (arr) {
  return Array.from(new Set(arr.filter(Boolean)))
}

/** 在单个父目录下按「通配目录名 + 固定子路径」展开候选 */
function expand (root, patterns) {
  if (!root || !isDir(root)) return []
  let names
  try { names = fs.readdirSync(root) } catch (_) { return [] }
  const out = []
  for (const { dir, sub } of patterns) {
    const re = wildcardToRegExp(dir)
    for (const name of names) {
      if (!re.test(name)) continue
      out.push(path.join(root, name, ...sub))
    }
  }
  return out
}

function findInPath (file) {
  const dirs = (process.env.PATH || '').split(path.delimiter).filter(Boolean)
  for (const d of dirs) {
    const candidate = path.join(d, file)
    if (isFile(candidate)) return candidate
  }
  return null
}

function commonRoots () {
  const home = os.homedir()
  const roots = [home]
  if (IS_WIN) {
    roots.push(
      process.env.LOCALAPPDATA ? path.join(process.env.LOCALAPPDATA, 'Programs') : '',
      process.env.PROGRAMFILES ? path.join(process.env.PROGRAMFILES, 'Huawei') : '',
      process.env['PROGRAMFILES(X86)'] ? path.join(process.env['PROGRAMFILES(X86)'], 'Huawei') : '',
      'C:\\env', 'D:\\env', 'C:\\', 'D:\\', 'E:\\'
    )
  } else {
    roots.push('/opt', '/usr/local', '/Applications')
  }
  return unique(roots)
}

function findHvigorw () {
  // 1) 显式指定完整路径
  for (const key of ['HVIGORW', 'OHOS_HVIGORW']) {
    if (process.env[key] && isFile(process.env[key])) return process.env[key]
  }

  // 2) CLI 根目录环境变量
  const envRoots = []
  for (const key of ['OHOS_CLI_HOME', 'DEVECO_CLI_HOME', 'COMMANDLINE_TOOLS_HOME', 'HVIGOR_HOME', 'DEVECO_HOME']) {
    if (process.env[key]) envRoots.push(process.env[key])
  }
  const toolSubPatterns = [
    ['bin', HVIGORW],
    ['command-line-tools', 'bin', HVIGORW],
    ['tools', 'hvigor', 'bin', HVIGORW],
    ['hvigor', 'bin', HVIGORW]
  ]
  for (const root of envRoots) {
    for (const sub of toolSubPatterns) {
      const p = path.join(root, ...sub)
      if (isFile(p)) return p
    }
  }

  // 3) PATH
  const fromPath = findInPath(HVIGORW)
  if (fromPath) return fromPath

  // 4) 常见安装根目录，通配符匹配 commandline-tools-* / DevEco Studio*
  const dirPatterns = [
    { dir: 'commandline-tools-*', sub: ['command-line-tools', 'bin', HVIGORW] },
    { dir: 'commandline-tools-*', sub: ['bin', HVIGORW] },
    { dir: 'DevEco Studio*', sub: ['tools', 'hvigor', 'bin', HVIGORW] },
    { dir: 'DevEcoStudio*', sub: ['tools', 'hvigor', 'bin', HVIGORW] }
  ]
  for (const root of commonRoots()) {
    const candidates = expand(root, dirPatterns)
    for (const p of candidates) {
      if (isFile(p)) return p
    }
    // 根本身就是 command-line-tools 目录
    const direct = path.join(root, 'tools', 'hvigor', 'bin', HVIGORW)
    if (isFile(direct)) return direct
  }
  return null
}

function findHdc (hvigorw) {
  for (const key of ['HDC', 'OHOS_HDC']) {
    if (process.env[key] && isFile(process.env[key])) return process.env[key]
  }
  const fromPath = findInPath(HDC)
  if (fromPath) return fromPath
  // 从 hvigorw 反推 command-line-tools 根目录 → sdk/default/openharmony/toolchains
  if (hvigorw) {
    let cur = path.dirname(hvigorw)
    for (let i = 0; i < 6; i++) {
      const p = path.join(cur, 'sdk', 'default', 'openharmony', 'toolchains', HDC)
      if (isFile(p)) return p
      const parent = path.dirname(cur)
      if (parent === cur) break
      cur = parent
    }
  }
  for (const root of commonRoots()) {
    const p = path.join(root, 'sdk', 'default', 'openharmony', 'toolchains', HDC)
    if (isFile(p)) return p
  }
  return null
}

/** 确保用户主目录 .npmrc 含 @ohos 仓库，否则 hvigor 拉不到 @ohos/hvigor-ohos-plugin */
function ensureNpmrc () {
  const file = path.join(os.homedir(), '.npmrc')
  let content = ''
  try { content = fs.readFileSync(file, 'utf8') } catch (_) {}
  if (/@ohos:registry\s*=/.test(content)) return
  const lines = [
    'registry=https://repo.huaweicloud.com/repository/npm/',
    '@ohos:registry=https://repo.harmonyos.com/npm/'
  ]
  const prefix = content && !content.endsWith('\n') ? '\n' : ''
  try {
    fs.writeFileSync(file, content + prefix + lines.join(os.EOL) + os.EOL)
    console.log('[ohos] 已自动配置用户目录 .npmrc（@ohos 仓库）')
  } catch (e) {
    console.warn('[ohos] 无法写入 .npmrc，请手动配置 @ohos:registry=https://repo.harmonyos.com/npm/：', e.message)
  }
}

function run (cmd, args, cwd) {
  console.log(`[ohos] ${cmd} ${args.join(' ')}`)
  const useShell = IS_WIN && /\.bat$/i.test(cmd)
  const res = useShell
    ? spawnSync(`"${cmd}" ${args.map((a) => /[\s"]/.test(a) ? `"${a}"` : a).join(' ')}`, { cwd, stdio: 'inherit', shell: true })
    : spawnSync(cmd, args, { cwd, stdio: 'inherit' })
  if (res.error) {
    console.error('[ohos] 执行失败：', res.error.message)
    process.exit(1)
  }
  return res.status
}

function findHap () {
  if (!isDir(BUILD_DIR)) return null
  const found = []
  function walk (dir) {
    for (const name of fs.readdirSync(dir)) {
      const full = path.join(dir, name)
      if (isDir(full)) walk(full)
      else if (name.endsWith('.hap')) found.push(full)
    }
  }
  walk(BUILD_DIR)
  found.sort((a, b) => fs.statSync(b).mtimeMs - fs.statSync(a).mtimeMs)
  return found[0] || null
}

function main () {
  const argv = process.argv.slice(2)
  const wantInstall = argv.includes('--install')
  const wantClean = argv.includes('--clean')
  const release = argv.includes('--release')

  const hvigorw = findHvigorw()
  if (!hvigorw) {
    console.error('[ohos] 未找到 hvigorw。请安装 HarmonyOS command-line-tools 或 DevEco Studio，')
    console.error('      并把其 bin 目录加入 PATH，或设置环境变量 OHOS_CLI_HOME / HVIGORW。')
    process.exit(1)
  }
  console.log('[ohos] hvigorw:', hvigorw)
  ensureNpmrc()

  const args = wantClean
    ? ['clean']
    : ['assembleHap', '--mode', 'module', '-p', 'module=entry@default', '-p', 'product=default', '--no-daemon']
  if (release && !wantClean) args.push('-p', 'buildMode=release')

  const code = run(hvigorw, args, HAP_DIR)
  if (code !== 0) process.exit(code)

  if (wantClean) return
  const hap = findHap()
  if (!hap) {
    console.error('[ohos] 构建成功但未找到 .hap 产物')
    process.exit(1)
  }
  console.log('[ohos] HAP 产物:', hap, `(${fs.statSync(hap).size} bytes)`)

  if (wantInstall) {
    const hdc = findHdc(hvigorw)
    if (!hdc) {
      console.error('[ohos] 未找到 hdc，请安装 command-line-tools 或设置 HDC 环境变量')
      process.exit(1)
    }
    const installCode = run(hdc, ['install', '-r', hap], HAP_DIR)
    process.exit(installCode)
  }
}

main()
