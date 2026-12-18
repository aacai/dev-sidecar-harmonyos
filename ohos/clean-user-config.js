#!/usr/bin/env node
'use strict'
/**
 * 用户配置自愈工具：清除「被 null 污染」的远程规则。
 *
 * 背景：
 *   上游 core 用 doDiff 把「用户配置」与「默认配置+远程配置」的差异存进 config.json，
 *   语义是：值为 null 表示「删除该规则」（见 merge.js 的 doDiff 与 deleteNullItems）。
 *   一旦 config.json 里出现 `dns.mapping['*.github.io'] = null` 这类条目，
 *   合并时就会把远程配置里的同名规则整条抹掉 —— 远程规则被整体删空，
 *   于是 GitHub 等需要国外 DNS / SNI 伪装的站点全部不通。
 *
 *   本工具的判定依据很直接：某个路径在远程配置里本来有值，
 *   而用户配置里却是 null —— 这不可能是用户「主动删除」，
 *   只可能是格式写错（例如把数组写成了对象）导致 doDiff 批量记成删除。
 *   这种 null 一律清掉，让远程规则恢复生效。
 *
 * 真正的「用户主动删除」也能区分：远程配置里该路径同样没有值时，
 *   那个 null 就是合法的删除标记，予以保留。
 *
 * 用法：
 *   node clean-user-config.js            # 清理并写回
 *   node clean-user-config.js --check    # 只检查，不写回（退出码 1 表示有污染）
 */
const path = require('node:path')
const fs = require('node:fs')
const Module = require('node:module')

const ROOT = __dirname
process.env.NODE_PATH = path.join(ROOT, 'node_modules')
Module._initPaths()

const DATA_DIR = path.join(ROOT, '.data')
process.env.USER_BASE_PATH = DATA_DIR
process.env.HOME = DATA_DIR

const REPO = path.resolve(ROOT, '..')
const CFG_PATH = path.join(DATA_DIR, '.dev-sidecar', 'config.json')
const CHECK_ONLY = process.argv.includes('--check')

/**
 * 取「基线」= 上游默认配置 + 远程配置（共享层）。
 *
 * 基准必须包含 defaultConfig，不能只看远程配置。
 * 上游合并配置的顺序是「默认 → 远程 → 用户」，随后对 null 调用 deleteNullItems：
 * 用户配置里的 app.mode: null 会把默认的 'default' 一起抹掉，
 * 于是 app.mode 整个键消失，代理关掉请求拦截退化成直连，被墙站点直接不通。
 * 而远程配置里根本没有 app.mode 这一项，只拿远程配置当基准就会把它误判成
 * 「合法删除标记」而保留下来。defaultConfig.app.mode 是有值的，
 * 以默认配置为基准时它会被正确识别为污染并清掉。
 */
function loadRemoteBaseline () {
  try {
    const loader = require(path.join(REPO, 'vendor/ds-core/core/src/config/local-config-loader.js'))
    const mergeApi = require(path.join(REPO, 'vendor/ds-core/core/src/merge.js'))
    const { defaultConfig } = require(path.join(REPO, 'packages/core/src/config/index.js'))
    const baseline = JSON.parse(JSON.stringify(defaultConfig))
    mergeApi.doMerge(baseline, loader.getRemoteConfig() || {})
    return baseline
  } catch (e) {
    console.error('读取远程配置失败，跳过清理:', e && e.message)
    return null
  }
}

/** 沿路径在基线里取值，取不到返回 undefined */
function baselineValue (base, segs) {
  let cur = base
  for (const s of segs) {
    if (cur == null || typeof cur !== 'object') return undefined
    cur = cur[s]
  }
  return cur
}

/** 收集所有 null 叶子，区分「污染」与「合法删除标记」 */
function collectNulls (obj, base, segs, polluted, intentional) {
  if (obj == null || typeof obj !== 'object') return
  for (const k of Object.keys(obj)) {
    const v = obj[k]
    const p = segs.concat(k)
    if (v === null) {
      // base 是「当前层」对应的基线片段，base[k] 即该路径在远程配置里的值
      const bv = (base != null && typeof base === 'object') ? base[k] : undefined
      if (bv !== null && bv !== undefined) polluted.push(p)
      else intentional.push(p)
      continue
    }
    collectNulls(v, (base != null && typeof base === 'object') ? base[k] : undefined, p, polluted, intentional)
  }
}

function deletePath (obj, segs) {
  let cur = obj
  for (let i = 0; i < segs.length - 1; i++) {
    if (cur == null || typeof cur !== 'object') return
    cur = cur[segs[i]]
  }
  if (cur != null && typeof cur === 'object') delete cur[segs[segs.length - 1]]
}

/** 递归删掉空对象（清完污染常留下空壳） */
function pruneEmpty (obj) {
  for (const k of Object.keys(obj)) {
    const v = obj[k]
    if (v && typeof v === 'object' && !Array.isArray(v)) {
      pruneEmpty(v)
      if (Object.keys(v).length === 0) delete obj[k]
    }
  }
}

function main () {
  if (!fs.existsSync(CFG_PATH)) {
    console.log('用户配置不存在，跳过:', CFG_PATH)
    return
  }
  const remote = loadRemoteBaseline()
  if (remote == null) return

  let user
  try {
    user = JSON.parse(fs.readFileSync(CFG_PATH, 'utf8'))
  } catch (e) {
    console.error('用户配置解析失败，不做改动:', e && e.message)
    return
  }

  const polluted = []
  const intentional = []
  collectNulls(user, remote, [], polluted, intentional)

  if (polluted.length === 0) {
    console.log('用户配置干净，无需清理（合法删除标记 ' + intentional.length + ' 处）')
    return
  }

  console.log('发现 ' + polluted.length + ' 处被 null 污染的规则（默认值/远程配置里本该有值）：')
  for (const p of polluted) {
    console.log('  ' + p.join('.') + '   基线值=' + JSON.stringify(baselineValue(remote, p)))
  }

  if (CHECK_ONLY) {
    console.log('\n--check 模式，未写回。')
    process.exit(1)
  }

  for (const p of polluted) deletePath(user, p)
  pruneEmpty(user)
  fs.writeFileSync(CFG_PATH, JSON.stringify(user, null, '\t'))
  console.log('\n已清理并写回 ' + CFG_PATH)
  console.log('保留的合法删除标记: ' + intentional.length + ' 处')
}

main()
