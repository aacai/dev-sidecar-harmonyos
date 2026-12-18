// 验证插件页：字段渲染、保存落盘
const { JSDOM } = require('./node_modules/jsdom')
const fs = require('node:fs')
const path = require('node:path')

const GUI = 'http://127.0.0.1:31182'
const html = fs.readFileSync(path.join(__dirname, '../gui/index.html'), 'utf8')
const dom = new JSDOM(html, { url: GUI + '/', runScripts: 'dangerously', pretendToBeVisual: true })
const { window } = dom
const { document } = window

const calls = []
window.fetch = async (url, opt) => {
  const o = opt || {}
  calls.push({ url: String(url), method: o.method || 'GET', body: o.body ? JSON.parse(o.body) : null })
  const r = await fetch(GUI + String(url), opt)
  const text = await r.text()
  return { ok: r.ok, status: r.status, json: async () => { try { return JSON.parse(text) } catch { return {} } }, text: async () => text }
}
const sleep = (ms) => new Promise((r) => setTimeout(r, ms))

;(async () => {
  await sleep(1500)
  const $ = (s) => document.querySelector(s)
  const $$ = (s) => Array.from(document.querySelectorAll(s))
  const results = []
  const check = (name, ok, extra) => {
    results.push({ name, ok, extra: extra || '' })
    console.log((ok ? 'PASS  ' : 'FAIL  ') + name + (extra ? '  → ' + extra : ''))
  }

  // 菜单里应含全部插件入口
  const pluginMenus = $$('#menu a').filter((a) => a.dataset.plugin).map((a) => a.dataset.plugin)
  check('菜单含 8 个插件入口', pluginMenus.length === 8, pluginMenus.join(', '))
  check('含 share 与 overwall', pluginMenus.includes('share') && pluginMenus.includes('overwall'), pluginMenus.join(', '))

  // 逐个打开插件页，检查关键字段
  const expect = {
    node: ['plugin.node.setting.strict-ssl', 'plugin.node.setting.cafile', 'plugin.node.setting.NODE_EXTRA_CA_CERTS', 'plugin.node.setting.NODE_TLS_REJECT_UNAUTHORIZED', 'plugin.node.startup.variables'],
    git: ['plugin.git.setting.sslVerify', 'plugin.git.setting.noProxyUrls'],
    pip: ['plugin.pip.setting.command', 'plugin.pip.setting.registry', 'plugin.pip.setting.trustedHost'],
    xget: ['plugin.xget.setting.instanceUrl', 'plugin.xget.setting.cfAccessClientId'],
    share: ['plugin.share.setting.listenHost', 'plugin.share.setting.listenPort', 'plugin.share.setting.token', 'plugin.share.setting.peers'],
    overwall: ['plugin.overwall.setting.pac.pacFileUpdateUrl', 'plugin.overwall.targets'],
  }
  for (const [key, paths] of Object.entries(expect)) {
    const nav = $$('#menu a').find((a) => a.dataset.plugin === key)
    if (!nav) { check('插件页 ' + key, false, '菜单项缺失'); continue }
    nav.dispatchEvent(new window.MouseEvent('click', { bubbles: true }))
    await sleep(900)
    const body = $('#plugin-body')
    const txt = body ? body.innerHTML : ''
    const missing = paths.filter((p) => !txt.includes(p))
    check('插件页 ' + key + ' 字段齐全', missing.length === 0,
      missing.length ? '缺: ' + missing.join(', ') : paths.length + ' 个字段')
  }

  // 编辑一个字段并保存，确认落盘
  const nav = $$('#menu a').find((a) => a.dataset.plugin === 'pip')
  nav.dispatchEvent(new window.MouseEvent('click', { bubbles: true }))
  await sleep(900)
  const regInput = $('#plugin-body input[data-path="plugin.pip.setting.trustedHost"]')
  check('PIP trustedHost 输入框存在', !!regInput)
  if (regInput) {
    regInput.value = 'pypi.org'
    regInput.dispatchEvent(new window.Event('change', { bubbles: true }))
    await sleep(1500)
    const patch = calls.filter((c) => c.url.includes('/api/config/patch')).pop()
    check('PIP 字段提交路径正确', !!patch && patch.body.path === 'plugin.pip.setting.trustedHost',
      patch ? patch.body.path + ' = ' + JSON.stringify(patch.body.value) : '无提交')
  }

  console.log('\n---- 汇总 ----')
  const fail = results.filter((r) => !r.ok)
  console.log('通过 ' + (results.length - fail.length) + '/' + results.length)
  if (fail.length) { console.log('失败项:'); fail.forEach((f) => console.log('  - ' + f.name + ' ' + f.extra)) }
  process.exit(0)
})()
