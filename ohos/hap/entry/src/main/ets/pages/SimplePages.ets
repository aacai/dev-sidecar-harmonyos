import { common } from '@kit.AbilityKit'
import { fileIo } from '@kit.CoreFileKit'
import { http } from '@kit.NetworkKit'
import { ApiClient, asArr, asBool, asNum, asObj, asStr, bytes, copyText, getPath, parseJsonOrNull, toast } from '../common/ApiClient'
import { COL_ACCENT, COL_BG, COL_CARD, COL_DIM, COL_ERR, COL_LINE, COL_MUTE, COL_OK, COL_TEXT, COL_WARN, PageHeader, SettingCard, JsonEditor, SwitchRow, TextFieldRow } from '../common/UI'

/* ================================================================== */
/* 服务分组                                                            */
/* ================================================================== */
@Component
export struct ServiceGroupPage {
  @State info: string = ''
  @State jsonText: string = ''
  @State keys: string[] = []

  aboutToAppear(): void {
    this.reload()
  }

  private async reload(): Promise<void> {
    try {
      const body: Record<string, Object> = await ApiClient.get('/api/config')
      const groups: Record<string, Object> = asObj(getPath(body.config, 'app.serviceGroups'))
      this.keys = Object.keys(groups)
      this.info = `分组数量：${this.keys.length}  ·  键名：${this.keys.slice(0, 20).join(', ') || '（无）'}${this.keys.length > 20 ? ' …' : ''}`
      this.jsonText = JSON.stringify(groups, null, 2)
    } catch (e) {
      toast('读取失败：' + (e as Error).message, 'err')
    }
  }

  private async save(): Promise<void> {
    const parsed: Object | null = parseJsonOrNull(this.jsonText)
    if (parsed === null) {
      toast('JSON 解析失败', 'err')
      return
    }
    try {
      await ApiClient.patch('app.serviceGroups', parsed, false)
      toast('分组配置已保存', 'ok')
      await this.reload()
    } catch (e) {
      toast('保存失败：' + (e as Error).message, 'err')
    }
  }

  build() {
    Scroll() {
      Column({ space: 14 }) {
        PageHeader({ title: '服务分组', subtitle: '域名分组规则的启用与编辑' })
        SettingCard({ title: '分组来源与规模' }) {
          Text(this.info).fontSize(12).fontColor(COL_DIM)
        }
        SettingCard({ title: '分组规则（app.serviceGroups）' }) {
          Column({ space: 10 }) {
            JsonEditor({ label: '分组 JSON', value: this.jsonText, hint: '上游用 JSON5 语法保存分组，此处按 JSON 展示；保存前会做解析校验。', onChange: (v: string) => { this.jsonText = v } })
            Row({ space: 8 }) {
              Button('保存分组配置').backgroundColor(COL_ACCENT).fontColor('#FFFFFFFF').onClick(() => this.save())
              Button('重新读取').backgroundColor(COL_CARD).fontColor(COL_TEXT).onClick(() => this.reload())
            }
          }
        }
      }
      .width('100%')
      .alignItems(HorizontalAlign.Start)
      .padding({ left: 24, right: 24, top: 20, bottom: 40 })
    }
    .width('100%')
    .height('100%')
    .backgroundColor(COL_BG)
  }
}

/* ================================================================== */
/* 系统代理 / 根证书                                                   */
/* ================================================================== */
@Component
export struct ProxyPage {
  @Prop @Watch('onTick') tick: number = 0
  onOpenCaGuide: () => void = () => {}
  @State proxyAddr: string = 'http://127.0.0.1:31181'
  @State certPath: string = ''
  @State caState: string = '检测中…'
  @State caStateColor: string = COL_MUTE
  @State caDetail: string = ''
  @State proxyRows: string[] = []
  @State proxyValues: boolean[] = []
  @State proxyKeys: string[] = []

  aboutToAppear(): void {
    this.load()
  }

  onTick(): void {
    this.load()
  }

  private async load(): Promise<void> {
    try {
      const st: Record<string, Object> = await ApiClient.get('/api/status')
      this.proxyAddr = 'http://127.0.0.1:' + asStr(getPath(st.config, 'server.port'), '31181')
      this.certPath = asStr(getPath(st.local, 'certPath'))
    } catch (e) {
      toast('读取状态失败：' + (e as Error).message, 'err')
    }
    await this.checkCa()
    await this.loadProxyConfig()
  }

  private async loadProxyConfig(): Promise<void> {
    try {
      const body: Record<string, Object> = await ApiClient.get('/api/config')
      const p: Record<string, Object> = asObj(getPath(body.config, 'proxy'))
      const labels: string[] = ['启用系统代理', '设置环境变量代理', '设置 CA Bundle', '同时代理 HTTP 请求', '自动更新国内域名白名单', '排除国内域名白名单']
      const keys: string[] = ['enabled', 'setEnv', 'setCaBundle', 'proxyHttp', 'autoUpdateDomesticDomainAllowList', 'excludeDomesticDomainAllowList']
      this.proxyRows = labels
      this.proxyKeys = keys
      this.proxyValues = keys.map((k: string) => asBool(p[k]))
    } catch (e) {
      // 忽略
    }
  }

  private async checkCa(): Promise<void> {
    try {
      const d: Record<string, Object> = await ApiClient.get('/api/ca-trust')
      this.caDetail = asStr(d.detail)
      if (d.trusted === true) {
        this.caState = '已信任'
        this.caStateColor = COL_OK
      } else if (d.trusted === false) {
        this.caState = '未信任'
        this.caStateColor = COL_WARN
      } else {
        this.caState = '未知'
        this.caStateColor = COL_MUTE
      }
    } catch (e) {
      this.caState = '检测失败'
      this.caDetail = (e as Error).message
      this.caStateColor = COL_ERR
    }
  }

  private async exportCert(): Promise<void> {
    try {
      const data: ArrayBuffer = await ApiClient.fetchCert()
      const ctx: common.UIAbilityContext = getContext(this) as common.UIAbilityContext
      const outPath: string = `${ctx.cacheDir}/dev-sidecar.ca.crt`
      const file: fileIo.File = fileIo.openSync(outPath, fileIo.OpenMode.CREATE | fileIo.OpenMode.TRUNC | fileIo.OpenMode.WRITE_ONLY)
      try {
        fileIo.writeSync(file.fd, data)
      } finally {
        fileIo.closeSync(file)
      }
      const ok: boolean = await copyText(outPath)
      toast(ok ? '证书已保存到应用目录并复制路径，请按安装步骤导入' : '证书已保存到 ' + outPath, 'ok')
      this.onOpenCaGuide()
    } catch (e) {
      toast('导出证书失败：' + (e as Error).message, 'err')
    }
  }

  private async toggleProxy(index: number, value: boolean): Promise<void> {
    const key: string = this.proxyKeys[index]
    if (!key) {
      return
    }
    try {
      await ApiClient.patch('proxy.' + key, value, false)
      toast('已保存 proxy.' + key + '（系统代理仍需手动设置）', 'ok')
    } catch (e) {
      toast('保存失败：' + (e as Error).message, 'err')
      await this.loadProxyConfig()
    }
  }

  build() {
    Scroll() {
      Column({ space: 14 }) {
        PageHeader({ title: '系统代理', subtitle: '系统代理与根证书配置' })
        Text('鸿蒙 PC 上系统代理无法由程序自动开关。请在系统网络设置里手动填写代理，或在应用内单独设置代理。')
          .fontSize(12).fontColor(COL_WARN).backgroundColor('#FF2A2418')
          .border({ width: 1, color: '#FF5E4723' }).borderRadius(8).padding(10).width('100%')

        SettingCard({ title: '代理地址' }) {
          Column({ space: 6 }) {
            Text('HTTP / HTTPS 代理：' + this.proxyAddr).fontSize(13).fontColor(COL_TEXT)
            Text('根证书：' + this.certPath).fontSize(12).fontColor(COL_MUTE)
            Button('复制代理地址').fontSize(12).backgroundColor(COL_CARD).fontColor(COL_TEXT)
              .onClick(async () => {
                const ok: boolean = await copyText(this.proxyAddr)
                toast(ok ? '已复制 ' + this.proxyAddr : '复制失败：' + this.proxyAddr, ok ? 'ok' : 'err')
              })
          }
          .width('100%')
          .alignItems(HorizontalAlign.Start)
        }

        SettingCard({ title: '根证书' }) {
          Column({ space: 8 }) {
            Text('状态：' + this.caState).fontSize(13).fontColor(this.caStateColor)
            Text(this.caDetail).fontSize(12).fontColor(COL_DIM)
            Flex({ wrap: FlexWrap.Wrap }) {
              Button('安装根证书（查看步骤）').fontSize(12).backgroundColor(COL_ACCENT).fontColor('#FFFFFFFF')
                .margin({ right: 8, bottom: 8 }).onClick(() => this.onOpenCaGuide())
              Button('导出根证书').fontSize(12).backgroundColor(COL_CARD).fontColor(COL_TEXT)
                .margin({ right: 8, bottom: 8 }).onClick(() => this.exportCert())
              Button('重新检测').fontSize(12).backgroundColor(COL_CARD).fontColor(COL_TEXT)
                .margin({ right: 8, bottom: 8 }).onClick(() => this.checkCa())
            }
          }
          .width('100%')
          .alignItems(HorizontalAlign.Start)
        }

        SettingCard({ title: '上游配置项（proxy.*）' }) {
          Column() {
            ForEach(this.proxyRows, (label: string, index: number) => {
              SwitchRow({
                label: label,
                keyPath: 'proxy.' + this.proxyKeys[index],
                checked: this.proxyValues[index],
                disabled: index === 0,
                onChange: (v: boolean) => this.toggleProxy(index, v)
              })
            }, (label: string, index: number) => index.toString())
          }
          .width('100%')
        }
      }
      .width('100%')
      .alignItems(HorizontalAlign.Start)
      .padding({ left: 24, right: 24, top: 20, bottom: 40 })
    }
    .width('100%')
    .height('100%')
    .backgroundColor(COL_BG)
  }
}

/* ================================================================== */
/* 日志与流量                                                          */
/* ================================================================== */
@Component
export struct TrafficPage {
  @Prop @Watch('onTick') tick: number = 0
  @State cards: string[] = ['—', '—', '—', '—']
  @State procLines: string[] = []
  @State domLines: string[] = []
  @State logs: string = '加载中…'

  aboutToAppear(): void {
    this.refresh()
  }

  onTick(): void {
    this.refresh()
  }

  private async refresh(): Promise<void> {
    try {
      const body: Record<string, Object> = await ApiClient.get('/api/traffic')
      const t: Record<string, Object> | null = body.traffic === null || body.traffic === undefined
        ? null : asObj(body.traffic)
      if (t === null) {
        this.cards = ['—', '—', '—', '—']
        this.procLines = ['暂无流量数据']
        this.domLines = ['暂无流量数据']
      } else {
        const tot: Record<string, Object> = asObj(t.total)
        this.cards = [
          asStr(tot.requests, '0'),
          asStr(tot.errors, '0') + '  (错误率 ' + (asNum(tot.errorRate) * 100).toFixed(2) + '%)',
          bytes(tot.bytesUp),
          bytes(tot.bytesDown)
        ]
        this.procLines = asArr(t.processStats).map((p: Object) => {
          const o: Record<string, Object> = asObj(p)
          return `${asStr(o.processName)}  连接 ${asStr(o.connections)}  请求 ${asStr(o.requests)}  错误 ${asStr(o.errors)}  上行 ${bytes(o.speedUp)}/s  下行 ${bytes(o.speedDown)}/s`
        })
        if (this.procLines.length === 0) {
          this.procLines = ['暂无进程流量']
        }
        this.domLines = asArr(t.domainStats).slice(0, 60).map((d: Object) => {
          const o: Record<string, Object> = asObj(d)
          return `${asStr(o.host)}  请求 ${asStr(o.requests)}  错误 ${asStr(o.errors)}  错误率 ${(asNum(o.errorRate) * 100).toFixed(2)}%`
        })
        if (this.domLines.length === 0) {
          this.domLines = ['暂无域名统计']
        }
      }
    } catch (e) {
      // 忽略
    }
    try {
      const r: Record<string, Object> = await ApiClient.get('/api/logs')
      this.logs = asStr(r.logs, '（暂无日志）')
    } catch (e) {
      // 忽略
    }
  }

  build() {
    Scroll() {
      Column({ space: 12 }) {
        PageHeader({ title: '日志与流量', subtitle: '实时请求统计与服务端日志' })
        Flex({ wrap: FlexWrap.Wrap, justifyContent: FlexAlign.SpaceBetween }) {
          ForEach(['总请求', '错误数', '累计上行', '累计下行'], (label: string, idx: number) => {
            Column({ space: 4 }) {
              Text(label).fontSize(12).fontColor(COL_MUTE)
              Text(this.cards[idx]).fontSize(17).fontColor(COL_TEXT)
            }
            .width('48%')
            .alignItems(HorizontalAlign.Start)
            .padding(12)
            .backgroundColor(COL_CARD)
            .border({ width: 1, color: COL_LINE })
            .borderRadius(10)
            .margin({ bottom: 10 })
          }, (label: string, idx: number) => idx.toString())
        }
        .width('100%')

        SettingCard({ title: '进程流量' }) {
          Column({ space: 4 }) {
            ForEach(this.procLines, (line: string, idx: number) => {
              Text(line).fontSize(11).fontColor(COL_DIM).fontFamily('monospace')
            }, (line: string, idx: number) => idx.toString())
          }
          .width('100%')
          .alignItems(HorizontalAlign.Start)
        }
        SettingCard({ title: '域名统计' }) {
          Column({ space: 4 }) {
            ForEach(this.domLines, (line: string, idx: number) => {
              Text(line).fontSize(11).fontColor(COL_DIM).fontFamily('monospace')
            }, (line: string, idx: number) => idx.toString())
          }
          .width('100%')
          .alignItems(HorizontalAlign.Start)
        }
        SettingCard({ title: '服务端日志' }) {
          Column({ space: 8 }) {
            Text(this.logs).fontSize(11).fontColor(COL_DIM).fontFamily('monospace').width('100%')
            Button('刷新日志').fontSize(12).backgroundColor(COL_CARD).fontColor(COL_TEXT)
              .onClick(() => this.refresh())
          }
          .width('100%')
          .alignItems(HorizontalAlign.Start)
        }
      }
      .width('100%')
      .alignItems(HorizontalAlign.Start)
      .padding({ left: 24, right: 24, top: 20, bottom: 40 })
    }
    .width('100%')
    .height('100%')
    .backgroundColor(COL_BG)
  }
}

/* ================================================================== */
/* GitHub 状态监控                                                     */
/* ================================================================== */
interface GhComponent {
  name: string
  status: string
  updated: string
}

@Component
export struct GithubStatusPage {
  @State components: GhComponent[] = []
  @State incidents: string[] = []
  @State message: string = '加载中…'

  aboutToAppear(): void {
    this.refresh()
  }

  private async refresh(): Promise<void> {
    const req: http.HttpRequest = http.createHttp()
    try {
      const resp: http.HttpResponse = await req.request('https://www.githubstatus.com/api/v2/summary.json', {
        method: http.RequestMethod.GET,
        connectTimeout: 10000,
        readTimeout: 15000
      })
      if (resp.responseCode < 200 || resp.responseCode >= 300) {
        throw new Error(`HTTP ${resp.responseCode}`)
      }
      const j: Record<string, Object> = asObj(JSON.parse(asStr(resp.result, '{}')))
      const list: GhComponent[] = []
      for (const c of asArr(j.components).slice(0, 40)) {
        const o: Record<string, Object> = asObj(c)
        list.push({ name: asStr(o.name), status: asStr(o.status), updated: asStr(o.updated) })
      }
      this.components = list
      this.incidents = asArr(j.incidents).map((i: Object) => {
        const o: Record<string, Object> = asObj(i)
        return `${asStr(o.name)} · ${asStr(o.status)} · ${asStr(o.impact)}`
      })
      this.message = ''
    } catch (e) {
      this.message = '获取失败：' + (e as Error).message + '（可能是网络受限）'
      this.components = []
      this.incidents = []
    } finally {
      req.destroy()
    }
  }

  private statusText(status: string): string {
    if (status === 'operational') {
      return '正常'
    }
    if (status === 'degraded_performance') {
      return '性能下降'
    }
    if (status === 'partial_outage') {
      return '部分中断'
    }
    if (status === 'major_outage') {
      return '严重中断'
    }
    return status
  }

  build() {
    Scroll() {
      Column({ space: 12 }) {
        PageHeader({ title: 'GitHub 状态监控', subtitle: '数据源 githubstatus.com' })
        SettingCard({ title: '组件状态' }) {
          Column({ space: 6 }) {
            if (this.message.length > 0) {
              Text(this.message).fontSize(12).fontColor(COL_MUTE)
            }
            ForEach(this.components, (c: GhComponent, idx: number) => {
              Row() {
                Text(c.name).fontSize(12).fontColor(COL_TEXT).layoutWeight(1)
                Text(this.statusText(c.status))
                  .fontSize(11)
                  .fontColor(c.status === 'operational' ? COL_OK : (c.status === 'degraded_performance' ? COL_WARN : COL_ERR))
                  .width(80)
                Text(c.updated).fontSize(10).fontColor(COL_MUTE).width(150)
              }
              .width('100%')
              .padding({ top: 4, bottom: 4 })
              .border({ width: { bottom: 1 }, color: COL_LINE })
            }, (c: GhComponent, idx: number) => idx.toString())
            Button('刷新').fontSize(12).backgroundColor(COL_ACCENT).fontColor('#FFFFFFFF')
              .onClick(() => this.refresh())
          }
          .width('100%')
        }
        SettingCard({ title: '进行中的事件' }) {
          Column({ space: 4 }) {
            if (this.incidents.length === 0) {
              Text('当前无进行中的事件').fontSize(12).fontColor(COL_MUTE)
            } else {
              ForEach(this.incidents, (line: string, idx: number) => {
                Text(line).fontSize(12).fontColor(COL_TEXT)
              }, (line: string, idx: number) => idx.toString())
            }
          }
          .width('100%')
          .alignItems(HorizontalAlign.Start)
        }
      }
      .width('100%')
      .alignItems(HorizontalAlign.Start)
      .padding({ left: 24, right: 24, top: 20, bottom: 40 })
    }
    .width('100%')
    .height('100%')
    .backgroundColor(COL_BG)
  }
}

/* ================================================================== */
/* 设置                                                                */
/* ================================================================== */
interface BoolSettingRow {
  label: string
  path: string
  checked: boolean
}

interface TextSettingRow {
  label: string
  path: string
  text: string
}

@Component
export struct SettingPage {
  @State fields: BoolSettingRow[] = []
  @State textFields: TextSettingRow[] = []

  aboutToAppear(): void {
    this.load()
  }

  private async load(): Promise<void> {
    try {
      const body: Record<string, Object> = await ApiClient.get('/api/config')
      const cfg: Record<string, Object> = asObj(body.config)
      const specs: string[] = [
        'app.autoChecked', 'app.showHomeAd', 'app.showShutdownTip', 'app.skipPreRelease',
        'app.startShowWindow', 'app.dock.hideWhenWinClose', 'app.remoteConfig.enabled',
        'app.logDisabled', 'app.logDetail'
      ]
      const labels: string[] = [
        '自动检查更新', '显示首页公告', '退出时提示', '跳过预发布版本',
        '启动时显示窗口', '关闭窗口时最小化到托盘', '启用远程配置',
        '禁用日志', '输出详细日志'
      ]
      const boolRows: BoolSettingRow[] = []
      for (let i: number = 0; i < specs.length; i++) {
        const row: BoolSettingRow = { label: labels[i], path: specs[i], checked: asBool(getPath(cfg, specs[i])) }
        boolRows.push(row)
      }
      this.fields = boolRows
      const tSpecs: string[] = ['app.theme', 'app.showHideShortcut', 'app.remoteConfig.url', 'app.remoteConfig.personalUrl', 'app.keepLogFileCount', 'app.maxLogFileSize']
      const tLabels: string[] = ['主题（dark / light）', '显示/隐藏快捷键', '共享远程配置地址', '个人远程配置地址', '保留日志文件数', '单个日志最大体积']
      const textRows: TextSettingRow[] = []
      for (let i: number = 0; i < tSpecs.length; i++) {
        const row: TextSettingRow = { label: tLabels[i], path: tSpecs[i], text: asStr(getPath(cfg, tSpecs[i], '')) }
        textRows.push(row)
      }
      this.textFields = textRows
    } catch (e) {
      toast('读取配置失败：' + (e as Error).message, 'err')
    }
  }

  private async toggle(index: number, v: boolean): Promise<void> {
    const path: string = this.fields[index].path
    try {
      await ApiClient.patch(path, v, false)
      this.fields[index].checked = v
      this.fields = this.fields.slice()
    } catch (e) {
      toast('保存失败：' + (e as Error).message, 'err')
    }
  }

  private async saveText(index: number, v: string): Promise<void> {
    const path: string = this.textFields[index].path
    const val: Object = path === 'app.keepLogFileCount' || path === 'app.maxLogFileSize' ? asNum(v, 0) : v
    try {
      await ApiClient.patch(path, val, false)
      this.textFields[index].text = v
      this.textFields = this.textFields.slice()
    } catch (e) {
      toast('保存失败：' + (e as Error).message, 'err')
    }
  }

  build() {
    Scroll() {
      Column({ space: 12 }) {
        PageHeader({ title: '设置', subtitle: '应用、远程配置与日志设置' })
        SettingCard({ title: '开关项' }) {
          Column() {
            ForEach(this.fields, (r: BoolSettingRow, idx: number) => {
              SwitchRow({ label: r.label, keyPath: r.path, checked: r.checked, onChange: (v: boolean) => this.toggle(idx, v) })
            }, (r: BoolSettingRow, idx: number) => idx.toString())
          }
          .width('100%')
        }
        SettingCard({ title: '文本与数值项' }) {
          Column() {
            ForEach(this.textFields, (r: TextSettingRow, idx: number) => {
              TextFieldRow({
                label: r.label,
                keyPath: r.path,
                value: r.text,
                numeric: r.path === 'app.keepLogFileCount' || r.path === 'app.maxLogFileSize',
                onChange: (v: string) => this.saveText(idx, v)
              })
            }, (r: TextSettingRow, idx: number) => idx.toString())
          }
          .width('100%')
        }
      }
      .width('100%')
      .alignItems(HorizontalAlign.Start)
      .padding({ left: 24, right: 24, top: 20, bottom: 40 })
    }
    .width('100%')
    .height('100%')
    .backgroundColor(COL_BG)
  }
}

/* ================================================================== */
/* 帮助中心                                                            */
/* ================================================================== */
interface HelpNode {
  title: string
  body: string
  children: HelpNode[]
}

@Component
export struct HelpPage {
  @State nodes: HelpNode[] = []
  @State message: string = '加载中…'

  aboutToAppear(): void {
    this.load()
  }

  private async load(): Promise<void> {
    try {
      const body: Record<string, Object> = await ApiClient.get('/api/config')
      const raw: Object = getPath(body.config, 'help.dataList')
      if (!Array.isArray(raw)) {
        this.message = '当前配置中没有帮助内容（help.dataList）。帮助中心由远程配置提供，可在「设置」里重新拉取远程配置。'
        return
      }
      this.nodes = this.parseNodes(asArr(raw))
      this.message = ''
    } catch (e) {
      this.message = '加载失败：' + (e as Error).message
    }
  }

  private parseNodes(list: Object[]): HelpNode[] {
    const out: HelpNode[] = []
    for (const item of list) {
      const o: Record<string, Object> = asObj(item)
      const children: Object = o.children || o.dataList || o.list
      out.push({
        title: asStr(o.title, asStr(o.name)),
        body: asStr(o.description, asStr(o.text, asStr(o.content))),
        children: Array.isArray(children) ? this.parseNodes(asArr(children)) : []
      })
    }
    return out
  }

  @Builder
  renderNodes(nodes: HelpNode[], depth: number): void {
    ForEach(nodes, (n: HelpNode, idx: number) => {
      Column({ space: 4 }) {
        Text(n.title).fontSize(depth === 0 ? 14 : 13).fontColor(COL_TEXT).fontWeight(depth === 0 ? FontWeight.Medium : FontWeight.Normal)
        if (n.body.length > 0) {
          Text(n.body).fontSize(12).fontColor(COL_MUTE)
        }
        if (n.children.length > 0) {
          Column({ space: 4 }) {
            this.renderNodes(n.children, depth + 1)
          }
          .margin({ left: 14 })
          .alignItems(HorizontalAlign.Start)
        }
      }
      .width('100%')
      .alignItems(HorizontalAlign.Start)
      .padding({ top: 4, bottom: 4 })
    }, (n: HelpNode, idx: number) => idx.toString())
  }

  build() {
    Scroll() {
      Column({ space: 12 }) {
        PageHeader({ title: '帮助中心', subtitle: '内容来自远程配置的 help.dataList' })
        SettingCard({ title: '帮助内容' }) {
          Column({ space: 4 }) {
            if (this.message.length > 0) {
              Text(this.message).fontSize(12).fontColor(COL_MUTE)
            } else {
              this.renderNodes(this.nodes, 0)
            }
          }
          .width('100%')
          .alignItems(HorizontalAlign.Start)
        }
      }
      .width('100%')
      .alignItems(HorizontalAlign.Start)
      .padding({ left: 24, right: 24, top: 20, bottom: 40 })
    }
    .width('100%')
    .height('100%')
    .backgroundColor(COL_BG)
  }
}
