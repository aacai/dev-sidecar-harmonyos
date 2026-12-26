import { ApiClient, asArr, asBool, asObj, asNum, asStr, getPath, parseJsonOrNull, toDomainRows, toDomains, toast, ActionBody } from '../common/ApiClient'
import { RowEditor, RowSpec } from '../common/RowEditor'
import { COL_ACCENT, COL_ACCENT_SOFT, COL_BG, COL_CARD, COL_DIM, COL_LINE, COL_MUTE, COL_TEXT, COL_WARN, PageHeader, SettingCard, JsonEditor, SwitchRow, TextFieldRow } from '../common/UI'

const TABS: string[] = [
  '基本设置', '拦截设置', '超时时间设置', 'TLS版本设置', '域名白名单',
  '自动兼容程序', 'IP预设置', 'DNS服务管理', 'DNS设置', 'ECH设置',
  'NAT64直连', 'IP测速', 'Cloudflare路由重定向'
]

const DEFAULT_DNS_PROVIDERS: string[] = ['local', 'aliyun', 'safe360', 'cf-DoT', 'bebasid', 'cf-DoH', 'cf-ip', 'rubyfish']

interface FieldSpec {
  path: string
  label: string
  kind: string // bool | text | number | json | select
  value: Object
  hint: string
  options: string[]
}

interface EditorSpec {
  store: string
  title: string
  mode: string // tls | whitelist | dns | domains
  rows: RowSpec[]
  paths: string[]
}

interface PatchItem {
  path: string
  value: Object
}

interface TlsVersionItem {
  enabled: boolean
  version: string
}

function field(path: string, label: string, kind: string, hint: string = '', options: string[] = []): FieldSpec {
  return { path: path, label: label, kind: kind, value: '', hint: hint, options: options }
}

function editor(store: string, title: string, mode: string, paths: string[]): EditorSpec {
  return { store: store, title: title, mode: mode, rows: [], paths: paths }
}

@Component
export struct ServerPage {
  @State tab: number = 0
  @State config: Record<string, Object> = {} as Record<string, Object>
  @State fields: FieldSpec[] = []
  @State editors: EditorSpec[] = []
  @State notes: string[] = []
  @State providerNames: string[] = []
  @State speedProviders: string[] = []
  @State speedChecked: boolean[] = []
  @State speedTable: string[] = []
  @State busy: boolean = false

  aboutToAppear(): void {
    this.loadConfig()
  }

  private async loadConfig(): Promise<void> {
    try {
      const body: Record<string, Object> = await ApiClient.get('/api/config')
      this.config = asObj(body.config)
      this.providerNames = this.dnsProviderNames()
      this.buildTab(this.tab)
    } catch (e) {
      toast('读取配置失败：' + (e as Error).message, 'err')
    }
  }

  private dnsProviderNames(): string[] {
    const providers: Record<string, Object> = asObj(getPath(this.config, 'server.dns.providers'))
    const keys: string[] = Object.keys(providers)
    const out: string[] = []
    if (keys.length > 0) {
      return keys
    }
    const mapping: Record<string, Object> = asObj(getPath(this.config, 'server.dns.mapping'))
    for (const name of DEFAULT_DNS_PROVIDERS) {
      out.push(name)
    }
    for (const k of Object.keys(mapping)) {
      const v: Object = mapping[k]
      if (typeof v === 'string' && !out.includes(v as string)) {
        out.push(v as string)
      }
    }
    return out
  }

  private initField(f: FieldSpec): void {
    const dflt: Object = f.kind === 'bool' ? false : (f.kind === 'number' ? 0 : '')
    const raw: Object = getPath(this.config, f.path, dflt)
    if (f.kind === 'json') {
      f.value = JSON.stringify(raw === undefined || raw === null ? {} : raw, null, 2)
    } else {
      f.value = raw === undefined || raw === null ? dflt : raw
    }
  }

  private initEditor(e: EditorSpec): void {
    const rows: RowSpec[] = []
    if (e.mode === 'tls') {
      const map: Record<string, Object> = asObj(getPath(this.config, e.paths[0]))
      for (const k of Object.keys(map)) {
        const v: Record<string, Object> = asObj(map[k])
        rows.push({
          key: k,
          value: asStr(v.version, 'TLSv1.3'),
          enabled: asBool(v.enabled, true),
          family: '4'
        })
      }
    } else if (e.mode === 'whitelist') {
      const map: Record<string, Object> = asObj(getPath(this.config, e.paths[0]))
      for (const k of Object.keys(map)) {
        rows.push({ key: k, value: map[k] === true ? 'true' : 'false', enabled: true, family: '4' })
      }
    } else if (e.mode === 'dns') {
      const map: Record<string, Object> = asObj(getPath(this.config, e.paths[0]))
      const fam: Record<string, Object> = asObj(getPath(this.config, e.paths[1]))
      for (const k of Object.keys(map)) {
        const raw: Object = map[k]
        const val: string = typeof raw === 'string' ? (raw as string) : (asStr(asObj(raw).dnsName))
        rows.push({ key: k, value: val, enabled: true, family: asStr(fam[k], '4') })
      }
    } else {
      const raw: Object = getPath(this.config, e.paths[0])
      for (const d of toDomainRows(raw)) {
        rows.push({ key: d, value: '', enabled: true, family: '4' })
      }
    }
    e.rows = rows
  }

  private buildTab(index: number): void {
    const fs: FieldSpec[] = []
    const es: EditorSpec[] = []
    const ns: string[] = []
    this.tab = index

    if (index === 0) {
      fs.push(
        field('server.enabled', '启用代理服务', 'bool'),
        field('server.host', '绑定IP', 'text'),
        field('server.port', '代理端口', 'number'),
        field('server.setting.NODE_TLS_REJECT_UNAUTHORIZED', '全局校验SSL', 'bool'),
        field('server.setting.verifySsl', '代理校验SSL', 'bool'),
        field('server.setting.allowTls12', '允许TLS1.2', 'bool'),
        field('server.setting.rootCaFile.certPath', '根证书', 'text'),
        field('server.setting.rootCaFile.keyPath', '根证书私钥', 'text'),
        field('server.intercept.enabled', '启用拦截', 'bool'),
        field('server.setting.script.enabled', '启用脚本', 'bool')
      )
    } else if (index === 1) {
      ns.push('规则值为 null 表示「删除该规则」。拦截开启后，远程配置里的域名规则会改写请求目标（SNI 伪装 / 换源站）并注入脚本。安全模式下此项为关闭。')
      fs.push(field('server.intercepts', '拦截规则（server.intercepts）', 'json', '形如 {"github.com": {".*": {"sni": "baidu.com"}}}'))
    } else if (index === 2) {
      fs.push(
        field('server.setting.defaultTimeout', '默认超时时间（请求）', 'number'),
        field('server.setting.defaultKeepAliveTimeout', '默认超时时间（连接）', 'number'),
        field('server.setting.timeoutMapping', '指定域名的超时时间', 'json', '形如 {"github.com": 30000}')
      )
    } else if (index === 3) {
      ns.push('每行右侧开关可单独启用/停用；远程下发的规则会显示为停用状态，由你自行启用。未匹配到或停用的域名遵循「允许TLS1.2」开关。')
      es.push(editor('tlsRows', '指定域名使用的 TLS 版本', 'tls', ['server.setting.tlsVersionMapping']))
    } else if (index === 4) {
      ns.push('配置为「不代理」的域名不会通过代理。')
      es.push(editor('wlRows', '域名白名单', 'whitelist', ['server.whiteList']))
    } else if (index === 5) {
      ns.push('自动兼容程序会根据错误信息调整兼容性设置，保存在 automaticCompatibleConfig.json。此处用于覆盖错误的兼容设置。')
      fs.push(field('server.compatible', '自动兼容程序（server.compatible）', 'json', '形如 {"github.com": {"rejectUnauthorized": true}}'))
    } else if (index === 6) {
      ns.push('优先级高于 DNS 设置。域名配置可使用通配符或正则。')
      fs.push(field('server.preSetIpList', 'IP 预设置（server.preSetIpList）', 'json', '形如 {"github.com": {"20.27.177.113": true}}'))
    } else if (index === 7) {
      fs.push(field('server.dns.providers', 'DNS 服务管理（server.dns.providers）', 'json', '形如 {"aliyun": {"server": "223.5.5.5"}}'))
    } else if (index === 8) {
      ns.push('这里配置哪些域名需要通过国外 DNS 服务器获取 IP 进行访问。')
      es.push(editor('dnsRows', '域名 DNS 映射（mapping + familyMapping）', 'dns', ['server.dns.mapping', 'server.dns.familyMapping']))
    } else if (index === 9) {
      fs.push(
        field('server.dns.ech.enabled', '启用ECH', 'bool'),
        field('server.dns.ech.dns', 'ECH专用DNS', 'text'),
        field('server.dns.ech.publicName', '共享ECH配置', 'text'),
        field('server.dns.ech.use', '上游使用ECH', 'bool'),
        field('server.dns.ech.tryAllProviders', '尝试其它DNS', 'bool'),
        field('server.dns.ech.parallelDelay', '并发查询延迟', 'number'),
        field('server.dns.ech.cacheSize', '缓存条数', 'number'),
        field('server.dns.ech.emptyTtl', '无ECH缓存', 'number'),
        field('server.dns.ech.minTtl', '最短缓存', 'number'),
        field('server.dns.ech.maxTtl', '最长缓存', 'number')
      )
      es.push(
        editor('echRows', 'ECH 域名列表', 'domains', ['server.dns.ech.domains']),
        editor('echPreSetRows', 'ECH 域名强制使用预设IP的例外名单', 'domains', ['server.dns.ech.preSetIpDomains'])
      )
    } else if (index === 10) {
      fs.push(
        field('server.dns.nat64.enabled', '启用NAT64', 'bool'),
        field('server.dns.nat64.prefix', 'NAT64前缀', 'text'),
        field('server.dns.nat64.dns', '解析用DNS', 'text'),
        field('server.dns.nat64.cacheTtl', 'A记录缓存', 'number')
      )
      es.push(editor('natRows', 'NAT64 域名列表', 'domains', ['server.dns.nat64.domains']))
    } else if (index === 11) {
      fs.push(
        field('server.dns.speedTest.enabled', '开启DNS测速', 'bool'),
        field('server.dns.speedTest.interval', '自动测试间隔', 'number'),
        field('server.setting.lowSpeedDelay', '慢速IP阈值', 'number')
      )
      const selected: string[] = getPath(this.config, 'server.dns.speedTest.dnsProviders', []) as string[]
      this.speedChecked = this.providerNames.map((n: string) => Array.isArray(selected) && selected.includes(n))
      es.push(editor('speedHostRows', '测速域名列表', 'domains', ['server.dns.speedTest.hostnameList']))
    } else if (index === 12) {
      fs.push(
        field('server.cloudflareRoute.enabled', '启用功能', 'bool'),
        field('server.cloudflareRoute.preferredEndpoint', '优选地址', 'text'),
        field('server.cloudflareRoute.mode', '模式（blacklist / whitelist）', 'select', '', ['blacklist', 'whitelist'])
      )
      es.push(editor('cfRows', 'Cloudflare 路由域名列表', 'domains', ['server.cloudflareRoute.domains']))
    }

    for (const f of fs) {
      this.initField(f)
    }
    for (const e of es) {
      this.initEditor(e)
    }
    this.fields = fs
    this.editors = es
    this.notes = ns
    this.speedTable = []
  }

  private toSelectOptions(vals: string[]): SelectOption[] {
    const out: SelectOption[] = []
    for (const v of vals) {
      const opt: SelectOption = { value: v }
      out.push(opt)
    }
    return out
  }

  private updateField(index: number, value: Object): void {
    this.fields[index].value = value
    this.fields = this.fields.slice()
  }

  private updateEditor(index: number, rows: RowSpec[]): void {
    this.editors[index].rows = rows
    this.editors = this.editors.slice()
  }

  private collectPatches(): PatchItem[] | null {
    const out: PatchItem[] = []
    for (const f of this.fields) {
      let v: Object = f.value
      if (f.kind === 'json') {
        const parsed: Object | null = parseJsonOrNull(asStr(f.value))
        if (parsed === null) {
          toast('JSON 解析失败：' + f.path, 'err')
          return null
        }
        v = parsed
      } else if (f.kind === 'number') {
        v = asNum(f.value, 0)
      } else if (f.kind === 'bool') {
        v = f.value === true
      } else {
        v = asStr(f.value)
      }
      out.push({ path: f.path, value: v })
    }

    for (const e of this.editors) {
      if (e.mode === 'tls') {
        const map: Record<string, Object> = {} as Record<string, Object>
        for (const r of e.rows) {
          const k: string = r.key.trim()
          if (!k) {
            continue
          }
          const item: TlsVersionItem = { enabled: r.enabled, version: r.value === 'TLSv1.2' ? 'TLSv1.2' : 'TLSv1.3' }
          map[k] = item
        }
        out.push({ path: e.paths[0], value: map })
      } else if (e.mode === 'whitelist') {
        const map: Record<string, Object> = {} as Record<string, Object>
        for (const r of e.rows) {
          const k: string = r.key.trim()
          if (!k) {
            continue
          }
          map[k] = r.value === 'true'
        }
        out.push({ path: e.paths[0], value: map })
      } else if (e.mode === 'dns') {
        const map: Record<string, Object> = {} as Record<string, Object>
        const fam: Record<string, Object> = {} as Record<string, Object>
        const curFam: Record<string, Object> = asObj(getPath(this.config, 'server.dns.familyMapping'))
        for (const r of e.rows) {
          const k: string = r.key.trim()
          if (!k || !r.value) {
            continue
          }
          map[k] = r.value
          if (r.family === '6' || curFam[k] !== undefined) {
            fam[k] = r.family
          }
        }
        out.push({ path: e.paths[0], value: map })
        out.push({ path: e.paths[1], value: fam })
      } else if (e.store === 'speedHostRows') {
        const list: string[] = []
        for (const r of e.rows) {
          const k: string = r.key.trim()
          if (k && !list.includes(k)) {
            list.push(k)
          }
        }
        out.push({ path: e.paths[0], value: list })
      } else {
        out.push({ path: e.paths[0], value: toDomains(e.rows.map((r: RowSpec) => r.key)) })
      }
    }

    // IP 测速 DNS 服务商多选
    if (this.tab === 11) {
      const selected: string[] = []
      for (let i: number = 0; i < this.providerNames.length; i++) {
        if (this.speedChecked[i]) {
          selected.push(this.providerNames[i])
        }
      }
      out.push({ path: 'server.dns.speedTest.dnsProviders', value: selected })
    }

    return out
  }

  private async save(): Promise<void> {
    const patches: PatchItem[] | null = this.collectPatches()
    if (patches === null) {
      return
    }
    this.busy = true
    try {
      for (const p of patches) {
        await ApiClient.patch(p.path, p.value, false)
      }
      toast('已保存，正在重启代理服务…', 'ok')
      const body: ActionBody = { action: 'restart' }
      await ApiClient.post('/api/server', body)
      await this.loadConfig()
    } catch (e) {
      toast('保存失败：' + (e as Error).message, 'err')
    } finally {
      this.busy = false
    }
  }

  private async fetchSpeedList(): Promise<void> {
    try {
      const body: Record<string, Object> = await ApiClient.get('/api/speed')
      const list: Record<string, Object> = asObj(body.speed)
      const keys: string[] = Object.keys(list)
      const lines: string[] = []
      if (keys.length === 0) {
        lines.push('暂无测速数据（可能未开启测速，或尚未产生记录）')
      } else {
        for (const k of keys) {
          const it: Record<string, Object> = asObj(list[k])
          const alive: Object[] = asArr(it.alive)
          lines.push(`${asStr(it.hostname, k)}  端口 ${asStr(it.port)}  ${alive.length > 0 ? '可用' : '不可用'}  备选IP ${asArr(it.backupList).length}`)
        }
      }
      this.speedTable = lines
    } catch (e) {
      toast('获取测速列表失败：' + (e as Error).message, 'err')
    }
  }

  private async retrySpeed(): Promise<void> {
    try {
      await ApiClient.post('/api/speed/retry')
      toast('已触发重新测速', 'ok')
    } catch (e) {
      toast('失败：' + (e as Error).message, 'err')
    }
  }

  build() {
    Column({ space: 10 }) {
      PageHeader({ title: '加速服务', subtitle: '对应上游「加速服务」页，共 13 个标签页' })

      Scroll() {
        Row({ space: 6 }) {
          ForEach(TABS, (name: string, index: number) => {
            Button(name)
              .fontSize(12)
              .padding({ left: 10, right: 10, top: 5, bottom: 5 })
              .backgroundColor(this.tab === index ? COL_ACCENT_SOFT : COL_CARD)
              .fontColor(this.tab === index ? '#FFCFE0FF' : COL_DIM)
              .onClick(() => this.buildTab(index))
          }, (name: string, index: number) => index.toString())
        }
      }
      .width('100%')
      .scrollable(ScrollDirection.Horizontal)
      .scrollBar(BarState.Off)

      Scroll() {
        Column({ space: 12 }) {
          ForEach(this.notes, (note: string, index: number) => {
            Text(note)
              .fontSize(12)
              .fontColor(COL_WARN)
              .backgroundColor('#FF2A2418')
              .border({ width: 1, color: '#FF5E4723' })
              .borderRadius(8)
              .padding(10)
              .width('100%')
          }, (note: string, index: number) => index.toString())

          SettingCard({ title: TABS[this.tab] }) {
            Column({ space: 4 }) {
              ForEach(this.fields, (f: FieldSpec, index: number) => {
                if (f.kind === 'bool') {
                  SwitchRow({
                    label: f.label,
                    keyPath: f.path,
                    checked: f.value === true,
                    onChange: (v: boolean) => this.updateField(index, v)
                  })
                } else if (f.kind === 'json') {
                  JsonEditor({
                    label: f.label,
                    keyPath: f.path,
                    hint: f.hint,
                    value: asStr(f.value),
                    onChange: (v: string) => this.updateField(index, v)
                  })
                } else if (f.kind === 'select') {
                  Row() {
                    Column({ space: 2 }) {
                      Text(f.label).fontSize(13).fontColor(COL_TEXT)
                      Text(f.path).fontSize(11).fontColor(COL_MUTE)
                    }
                    .alignItems(HorizontalAlign.Start)
                    .layoutWeight(1)
                    Select(this.toSelectOptions(f.options))
                      .selected(Math.max(0, f.options.indexOf(asStr(f.value))))
                      .font({ size: 12 })
                      .backgroundColor('#FF10141B')
                      .width(180)
                      .onSelect((idx: number, val?: string) => this.updateField(index, val || ''))
                  }
                  .width('100%')
                  .padding({ top: 8, bottom: 8 })
                  .border({ width: { bottom: 1 }, color: COL_LINE })
                } else {
                  TextFieldRow({
                    label: f.label,
                    keyPath: f.path,
                    value: asStr(f.value),
                    numeric: f.kind === 'number',
                    onChange: (v: string) => this.updateField(index, v)
                  })
                }
              }, (f: FieldSpec, index: number) => index.toString())

              // IP 测速：DNS 服务商多选
              if (this.tab === 11) {
                Column({ space: 6 }) {
                  Text('使用以下DNS获取IP进行测速（可多选）')
                    .fontSize(12)
                    .fontColor(COL_DIM)
                  Flex({ wrap: FlexWrap.Wrap }) {
                    ForEach(this.providerNames, (name: string, idx: number) => {
                      Row({ space: 4 }) {
                        Checkbox().select(this.speedChecked[idx]).onChange((v: boolean) => {
                          this.speedChecked[idx] = v
                          this.speedChecked = this.speedChecked.slice()
                        })
                        Text(name).fontSize(12).fontColor(COL_TEXT)
                      }
                      .margin({ right: 10, bottom: 6 })
                    }, (name: string, idx: number) => idx.toString())
                  }
                }
                .width('100%')
                .alignItems(HorizontalAlign.Start)
                .padding({ top: 10 })
              }

              ForEach(this.editors, (e: EditorSpec, index: number) => {
                RowEditor({
                  title: e.title,
                  mode: e.mode,
                  rows: e.rows,
                  providers: this.providerNames,
                  onChange: (rows: RowSpec[]) => this.updateEditor(index, rows)
                })
              }, (e: EditorSpec, index: number) => index.toString())

              Row({ space: 8 }) {
                Button('保存并重启')
                  .fontSize(13)
                  .backgroundColor(COL_ACCENT)
                  .fontColor('#FFFFFFFF')
                  .enabled(!this.busy)
                  .onClick(() => this.save())

                if (this.tab === 11) {
                  Button('获取测速列表')
                    .fontSize(12)
                    .backgroundColor(COL_CARD)
                    .fontColor(COL_TEXT)
                    .onClick(() => this.fetchSpeedList())
                  Button('重新测速')
                    .fontSize(12)
                    .backgroundColor(COL_CARD)
                    .fontColor(COL_TEXT)
                    .onClick(() => this.retrySpeed())
                }
              }
              .margin({ top: 12 })

              if (this.tab === 11 && this.speedTable.length > 0) {
                Column({ space: 4 }) {
                  ForEach(this.speedTable, (line: string, idx: number) => {
                    Text(line).fontSize(11).fontColor(COL_DIM).fontFamily('monospace')
                  }, (line: string, idx: number) => idx.toString())
                }
                .width('100%')
                .alignItems(HorizontalAlign.Start)
                .padding(10)
                .backgroundColor('#FF10141B')
                .borderRadius(6)
              }
            }
            .width('100%')
          }
        }
        .width('100%')
        .alignItems(HorizontalAlign.Start)
      }
      .layoutWeight(1)
      .width('100%')
    }
    .width('100%')
    .height('100%')
    .padding({ left: 24, right: 24, top: 20, bottom: 20 })
    .backgroundColor(COL_BG)
  }
}
