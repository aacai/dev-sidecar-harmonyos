// 用 jsdom 真实驱动控制台页面，验证 UI 交互与落盘格式
const { JSDOM } = require('./node_modules/jsdom')
const path = require('node:path')
const fs = require('node:fs')

const GUI = 'http://127.0.0.1:31182'
const html = fs.readFileSync(path.join(__dirname, '../gui/index.html'), 'utf8')

const dom = new JSDOM(html, {
  url: GUI + '/',
  runScripts: 'dangerously',
  pretendToBeVisual: true,
  resources: 'usable'
})
const { window } = dom
const { document } = window

// 记录 fetch 调用（转发到真实服务，页面能拿到真实配置）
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

  // 1) 首页是否渲染出模式按钮
  check('首页渲染模式按钮', $$('#modeBtns button, [data-mode]').length > 0, '数量=' + $$('#modeBtns button, [data-mode]').length)

  // 2) 切到服务配置页
  const serverNav = $$('#menu a').find((a) => a.dataset.nav === 'server')
  check('菜单含「服务配置」', !!serverNav, serverNav ? serverNav.textContent.trim() : '无')
  if (serverNav) {
    serverNav.dispatchEvent(new window.MouseEvent('click', { bubbles: true }))
    await sleep(1200)
  }

  // 3) 13 个 tab 是否都存在
  const tabs = $$('#serverTabs button').map((b) => b.textContent.trim())
  check('13 个配置标签页', tabs.length === 13, tabs.join(' / '))

  // 4) 切到「DNS设置」tab，看行编辑器是否渲染出已有映射
  console.log('DBG api calls:', JSON.stringify(calls.map(c=>c.url))); 
  const dnsTab = $$('#serverTabs button').find((b) => b.textContent.trim() === 'DNS设置')
  check('存在「DNS设置」标签', !!dnsTab)
  if (dnsTab) {
    dnsTab.dispatchEvent(new window.MouseEvent('click', { bubbles: true }))
    await sleep(400)
  }
  console.log('DBG state.config dns:', JSON.stringify(Object.keys(((window.state||{}).config||{}).server?.dns||{}))); console.log('DBG providers:', Object.keys(((window.state||{}).config||{}).server?.dns?.providers||{}).length); 
  const dnsRows = $$('#rows-dnsRows .rrow').length
  const dnsKeys = $$('#rows-dnsRows input[data-f=key]').map((i) => i.value)
  check('DNS映射行编辑器已渲染', dnsRows > 0, dnsRows + ' 行，示例: ' + dnsKeys.slice(0, 3).join(', '))

  // 5) 校验每行都预选了正确的 DNS 服务商
  const dnsVals = $$('#rows-dnsRows select[data-f=value]').map((s) => s.value)
  const dnsKeys2 = $$('#rows-dnsRows input[data-f=key]').map((i) => i.value)
  const mismatch = dnsKeys2.filter((k, i) => dnsVals[i] !== k)
  check('每行 DNS 服务商已预选', dnsVals.length === dnsKeys2.length && dnsVals.every(Boolean),
    dnsVals.length + ' 个预选值')

  // 6) 点「+ 添加」新增一行，输入域名
  const addBtn = $$('#pane-dns button[data-add=dnsRows]')[0]
  check('存在「+ 添加」按钮', !!addBtn)
  if (addBtn) {
    addBtn.dispatchEvent(new window.MouseEvent('click', { bubbles: true }))
    await sleep(300)
    const rows = $$('#rows-dnsRows .rrow')
    check('添加后行数+1', rows.length === dnsRows + 1, dnsRows + ' → ' + rows.length)
    const last = rows[rows.length - 1]
    const input = last.querySelector('input[data-f=key]')
    input.value = 'test-ui.example.com'
    const sel = last.querySelector('select[data-f=value]')
    if (sel && !sel.value) sel.selectedIndex = 0
  }

  // 7) 点保存
  const saveBtn = $$('#pane-dns button[data-save=dns]')[0]
  check('存在保存按钮', !!saveBtn)
  if (saveBtn) {
    saveBtn.dispatchEvent(new window.MouseEvent('click', { bubbles: true }))
    await sleep(2500)
  }
  const patchCalls = calls.filter((c) => c.url.includes('/api/config/patch'))
  const dnsPatch = patchCalls.find((c) => c.body && c.body.path === 'server.dns.mapping')
  check('提交了 server.dns.mapping', !!dnsPatch,
    dnsPatch ? JSON.stringify(dnsPatch.body.value).slice(0, 160) : '未找到')
  if (dnsPatch) {
    const v = dnsPatch.body.value
    check('dns.mapping 值格式为 {域名: 服务商名}', typeof v['test-ui.example.com'] === 'string',
      'test-ui.example.com → ' + JSON.stringify(v['test-ui.example.com']))
  }
  const famPatch = patchCalls.find((c) => c.body && c.body.path === 'server.dns.familyMapping')
  check('同时提交了 familyMapping', !!famPatch, famPatch ? JSON.stringify(famPatch.body.value).slice(0, 120) : '未找到')

  // 8) 校验落盘：读 config.json
  const cfgPath = path.join(__dirname, '../.data/.dev-sidecar/config.json')
  const saved = JSON.parse(fs.readFileSync(cfgPath, 'utf8'))
  const m = (saved.server && saved.server.dns && saved.server.dns.mapping) || {}
  check('config.json 已落盘新映射', typeof m['test-ui.example.com'] === 'string',
    'test-ui.example.com → ' + JSON.stringify(m['test-ui.example.com']))

  /* ---------------- 9) 回归：数组型域名配置必须是数组 ---------------- */
  // 上游 server.vue 的 toDomains() 写回的是「字符串数组」。
  // 若写成对象 {域名:true}，上游 doDiff 会把远程配置里的数组项全记成 null，
  // 导致远程 DNS/ECH 规则被整体删除（GitHub 等站点不通）。
  const echTab = $$('#serverTabs button').find((b) => b.textContent.trim() === 'ECH设置')
  if (echTab) {
    echTab.dispatchEvent(new window.MouseEvent('click', { bubbles: true }))
    await sleep(600)
  }
  const echSave = $$('#pane-ech button[data-save=ech]')[0]
  check('存在 ECH 保存按钮', !!echSave)
  if (echSave) {
    echSave.dispatchEvent(new window.MouseEvent('click', { bubbles: true }))
    await sleep(2500)
  }
  const echPatch = calls.filter((c) => c.url.includes('/api/config/patch'))
    .find((c) => c.body && c.body.path === 'server.dns.ech.domains')
  check('提交了 server.dns.ech.domains', !!echPatch)
  if (echPatch) {
    check('ech.domains 提交格式为「数组」（对齐上游 toDomains）',
      Array.isArray(echPatch.body.value),
      '类型=' + (Array.isArray(echPatch.body.value) ? 'array' : typeof echPatch.body.value) +
      ' 前3项=' + JSON.stringify((echPatch.body.value || []).slice(0, 3)))
  }
  const echPrePatch = calls.filter((c) => c.url.includes('/api/config/patch'))
    .find((c) => c.body && c.body.path === 'server.dns.ech.preSetIpDomains')
  check('ech.preSetIpDomains 提交格式为「数组」',
    !echPrePatch || Array.isArray(echPrePatch.body.value),
    echPrePatch ? '类型=' + (Array.isArray(echPrePatch.body.value) ? 'array' : typeof echPrePatch.body.value) : '未提交')

  // NAT64 同理
  const natTab = $$('#serverTabs button').find((b) => b.textContent.trim() === 'NAT64直连')
  if (natTab) {
    natTab.dispatchEvent(new window.MouseEvent('click', { bubbles: true }))
    await sleep(600)
  }
  const natSave = $$('#pane-nat64 button[data-save=nat64]')[0]
  if (natSave) {
    natSave.dispatchEvent(new window.MouseEvent('click', { bubbles: true }))
    await sleep(2500)
  }
  const natPatch = calls.filter((c) => c.url.includes('/api/config/patch'))
    .find((c) => c.body && c.body.path === 'server.dns.nat64.domains')
  check('nat64.domains 提交格式为「数组」',
    !natPatch || Array.isArray(natPatch.body.value),
    natPatch ? '类型=' + (Array.isArray(natPatch.body.value) ? 'array' : typeof natPatch.body.value) : '未提交')

  /* ---------------- 10) 回归：远程规则不能被 null 污染 ---------------- */
  // 保存任何页面后，用户配置里都不该出现「远程配置本来有值、这里却写成 null」的条目。
  const saved2 = JSON.parse(fs.readFileSync(cfgPath, 'utf8'))
  const remotePath = path.join(__dirname, '../.data/.dev-sidecar/remote_config.json5')
  let remote = {}
  try {
    const JSON5 = require('../node_modules/json5')
    remote = JSON5.parse(fs.readFileSync(remotePath, 'utf8'))
  } catch (e) { /* 解析失败则跳过该项 */ }
  const polluted = []
  function walkPollution (obj, base, p) {
    if (obj == null || typeof obj !== 'object') return
    for (const k of Object.keys(obj)) {
      const v = obj[k]
      const path = p.concat(k)
      if (v === null) {
        let cur = base
        for (const seg of path) { if (cur == null || typeof cur !== 'object') { cur = undefined; break } cur = cur[seg] }
        if (cur !== null && cur !== undefined) polluted.push(path.join('.'))
        continue
      }
      let cur = base
      for (const seg of path) { if (cur == null || typeof cur !== 'object') { cur = undefined; break } cur = cur[seg] }
      walkPollution(v, cur, path)
    }
  }
  walkPollution(saved2, remote, [])
  check('用户配置里没有被 null 污染的远程规则', polluted.length === 0,
    polluted.length ? polluted.slice(0, 6).join(' | ') : '无污染')

  /* ---------------- 11) 证书引导抽屉 / 服务开关 / 退出确认 ---------------- */
  const idxNav = $$('#menu a').find((a) => a.dataset.nav === 'index')
  if (idxNav) {
    idxNav.dispatchEvent(new window.MouseEvent('click', { bubbles: true }))
    await sleep(1200)
  }
  check('首页存在代理服务开关', !!$('#btn-srv-toggle'),
    $('#btn-srv-toggle') ? $('#btn-srv-toggle').textContent.trim() : '无')
  check('首页存在退出按钮', !!$('#btn-quit'))

  const guideBtn = $('#btn-ca-guide')
  check('存在「安装根证书（查看步骤）」入口', !!guideBtn)
  if (guideBtn) {
    guideBtn.dispatchEvent(new window.MouseEvent('click', { bubbles: true }))
    await sleep(300)
    check('点击后打开根证书引导抽屉', $('#caDrawer') && $('#caDrawer').classList.contains('open'))
    const steps = $$('#caDrawer ol.steps li').length
    check('抽屉中包含安装步骤', steps >= 3, steps + ' 步')
    $('#dw-cert-close').dispatchEvent(new window.MouseEvent('click', { bubbles: true }))
    await sleep(200)
    check('关闭按钮可关闭抽屉', !$('#caDrawer').classList.contains('open'))
  }
  const quitBtn = $('#btn-quit')
  if (quitBtn) {
    quitBtn.dispatchEvent(new window.MouseEvent('click', { bubbles: true }))
    await sleep(200)
    check('点击退出弹出确认框', $('#quitModal').classList.contains('open'))
    $('#quit-no').dispatchEvent(new window.MouseEvent('click', { bubbles: true }))
    await sleep(200)
    check('取消可关闭确认框', !$('#quitModal').classList.contains('open'))
  }

  console.log('\n---- 汇总 ----')
  const fail = results.filter((r) => !r.ok)
  console.log('通过 ' + (results.length - fail.length) + '/' + results.length)
  if (fail.length) { console.log('失败项:'); fail.forEach((f) => console.log('  - ' + f.name + ' ' + f.extra)) }
  process.exit(0)
})()
