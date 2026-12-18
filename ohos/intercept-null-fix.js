#!/usr/bin/env node
'use strict'
// 上游 ds-core 的 null 拦截规则崩溃修复（鸿蒙移植层自带，不改动上游代码）。
//
// 背景：
//   上游用 null 表示「删除某条规则」（见 vendor/ds-core/core/src/merge.js 的 doDiff：
//   被删除的属性置为 null，合并时再由 deleteNullItems 剔除）。
//   但 intercepts 的清洗只发生在 util.match.js 的 matchHostname 一路，
//   buildIntercepts 这一路漏掉了，
//   导致 intercepts[host][path] === null 时下游读取 null.script 抛
//   "Cannot read properties of null (reading 'script')"。
//
// 做法：
//   不改上游文件，而是在配置送入核心之前用上游自己的 deleteNullItems 清洗，
//   语义与上游 matchHostname 完全一致（同一个函数）。
//   这样 ds-core 子模块保持上游原样，别人 clone 下来不会因子模块指针失效而断掉。

const path = require('node:path')

const REPO = path.resolve(__dirname, '..')

/**
 * 递归剔除值为 null / '[delete]' 的项。
 * 优先复用上游 merge.js 的实现；拿不到时用等价的本地实现兜底。
 */
function deleteNullItems (target) {
  try {
    const mergeApi = require(path.join(REPO, 'vendor/ds-core/core/src/merge.js'))
    if (mergeApi && typeof mergeApi.deleteNullItems === 'function') {
      mergeApi.deleteNullItems(target)
      return target
    }
  } catch (_) {
    // 上游路径不可用时走下面的兜底实现
  }
  localDeleteNullItems(target)
  return target
}

function localDeleteNullItems (target) {
  if (!target || typeof target !== 'object') return
  for (const key of Object.keys(target)) {
    const item = target[key]
    if (item == null || item === '[delete]') {
      delete target[key]
      continue
    }
    if (typeof item === 'object') localDeleteNullItems(item)
  }
}

/**
 * 清洗整份配置里的 null 拦截规则。
 * 只动 intercepts —— 这是上游唯一会因 null 崩溃的路径，
 * 其他位置（dns.mapping 等）上游本来就能正确处理 null 语义，动它们反而会破坏「null 表示删除」的约定。
 */
function sanitizeIntercepts (conf) {
  if (!conf || !conf.server) return conf
  const intercepts = conf.server.intercepts
  if (!intercepts) return conf
  deleteNullItems(intercepts)
  return conf
}

module.exports = { deleteNullItems, localDeleteNullItems, sanitizeIntercepts }
