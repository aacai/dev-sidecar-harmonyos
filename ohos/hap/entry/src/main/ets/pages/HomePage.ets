import { ApiClient, asBool, asObj, asStr, getPath, toast, StatusResponse, CaTrust, TrafficStats, ModeBody, ActionBody, PluginBody } from '../common/ApiClient'
import { COL_ACCENT, COL_ACCENT_SOFT, COL_BG, COL_CARD, COL_DIM, COL_ERR, COL_LINE, COL_MUTE, COL_OK, COL_TEXT, COL_WARN, PageHeader, SettingCard, badgeColor } from '../common/UI'

interface CardData {
  label: string
  value: string
  sub: string
  kind: string
}

@Component
export struct HomePage {
  @Prop @Watch('onTick') tick: number = 0
  onQuit: () => void = () => {}
  onOpenCaGuide: () => void = () => {}

  @State cards: CardData[] = []
  @State running: boolean = false
  @State mode: string = 'default'
  @State modeNote: string = ''
  @State pluginRows: string[] = []
  @State pluginEnabled: boolean[] = []
  @State pluginRunning: boolean[] = []
  @State pluginLocked: boolean[] = []
  @State caTrusted: boolean | null = null
  @State caDetail: string = ''
  @State busy: boolean = false
  private caCacheAt: number = 0
  private caCache: CaTrust | null = null
  private pluginKeys: string[] = []

  aboutToAppear(): void {
    this.refresh()
  }

  onTick(): void {
    this.refresh()
  }

  private async refresh(): Promise<void> {
    try {
      const body: Record<string, Object> = await ApiClient.get('/api/status')
      const s: StatusResponse = {
        local: asObj(body.local),
        status: asObj(body.status),
        config: asObj(body.config),
        userConfig: asObj(body.userConfig),
        traffic: body.traffic as TrafficStats | null,
        speed: asObj(body.speed)
      }
      const cfg: Record<string, Object> = s.config
      const st: Record<string, Object> = s.status
      const srvOn: boolean = asBool(getPath(st, 'server.enabled'))
      const mode: string = asStr(getPath(cfg, 'app.mode', 'default'), 'default')
      const interceptOn: boolean = asBool(getPath(cfg, 'server.intercept.enabled'))
      const rules: Record<string, Object> = asObj(getPath(cfg, 'server.intercepts'))
      const speedOn: boolean = asBool(getPath(cfg, 'server.dns.speedTest.enabled'))
      const owOn: boolean = asBool(getPath(cfg, 'plugin.overwall.enabled'))
      const certOk: boolean = asBool(getPath(body.local, 'cert'))
      const certPath: string = asStr(getPath(body.local, 'certPath'))

      this.running = srvOn
      this.mode = mode
      this.cards = [
        { label: '代理服务', value: srvOn ? '运行中' : '已停止', sub: '127.0.0.1:' + asStr(getPath(cfg, 'server.port'), '31181'), kind: srvOn ? 'ok' : 'off' },
        { label: '当前模式', value: mode === 'safe' ? '安全模式' : (mode === 'ow' ? '增强模式' : '默认模式'), sub: 'app.mode = ' + mode, kind: 'accent' },
        { label: '拦截规则', value: interceptOn ? '已开启' : '已关闭', sub: '规则数 ' + Object.keys(rules).length.toString(), kind: interceptOn ? 'warn' : 'ok' },
        { label: 'IP 测速', value: speedOn ? '已开启' : '已关闭', sub: 'server.dns.speedTest.enabled', kind: speedOn ? 'ok' : 'off' },
        { label: '增强功能', value: owOn ? '已开启' : '已关闭', sub: '需 setting.json 解锁', kind: owOn ? 'err' : 'off' },
        { label: '根证书', value: certOk ? '已生成' : '未生成', sub: certPath, kind: certOk ? 'ok' : 'off' }
      ]

      if (mode === 'safe') {
        this.modeNote = '当前为安全模式：不拦截请求（不做 SNI 改写、不注入脚本），仅开启 IP 测速与预设 IP 兜底，关闭增强功能。这是推荐模式。'
      } else if (mode === 'default') {
        this.modeNote = '当前为默认模式：已开启请求拦截，远程配置里的域名规则会生效。若只想正常代理、避免规则改写，请切回安全模式。'
      } else {
        this.modeNote = '当前为增强模式：拦截规则与增强功能均开启。增强功能需要 setting.json 里 overwall=true 才被上游允许，桥接层会拦截。'
      }

      const plugins: Record<string, Object> = asObj(getPath(cfg, 'plugin'))
      const stPlugins: Record<string, Object> = asObj(getPath(st, 'plugin'))
      const keys: string[] = Object.keys(plugins)
      const names: string[] = []
      const enabled: boolean[] = []
      const running: boolean[] = []
      const locked: boolean[] = []
      for (const k of keys) {
        const p: Record<string, Object> = asObj(plugins[k])
        names.push(k === 'overwall' ? '增强功能 (overwall)' : asStr(p.name, k))
        enabled.push(asBool(p.enabled))
        running.push(asBool(getPath(stPlugins, `${k}.enabled`)))
        locked.push(k === 'overwall')
      }
      this.pluginKeys = keys
      this.pluginRows = names
      this.pluginEnabled = enabled
      this.pluginRunning = running
      this.pluginLocked = locked

      if (this.caCache === null || Date.now() - this.caCacheAt > 60000) {
        this.checkCaTrust(false)
      }
    } catch (e) {
      toast('读取状态失败：' + (e as Error).message, 'err')
    }
  }

  private async checkCaTrust(force: boolean): Promise<void> {
    if (!force && this.caCache !== null && Date.now() - this.caCacheAt < 60000) {
      this.caTrusted = this.caCache.trusted
      this.caDetail = this.caCache.detail
      return
    }
    try {
      const r: Record<string, Object> = await ApiClient.get('/api/ca-trust')
      const d: CaTrust = {
        certPath: asStr(r.certPath),
        exists: asBool(r.exists),
        trusted: r.trusted === true ? true : (r.trusted === false ? false : null),
        proxyOk: r.proxyOk === true ? true : (r.proxyOk === false ? false : null),
        detail: asStr(r.detail)
      }
      this.caCache = d
      this.caCacheAt = Date.now()
      this.caTrusted = d.trusted
      this.caDetail = d.detail
    } catch (e) {
      this.caTrusted = null
      this.caDetail = (e as Error).message
    }
  }

  private async switchMode(mode: string): Promise<void> {
    if (mode === 'ow') {
      toast('增强模式被上游拦截：需要 setting.json 中 overwall=true 才允许启用', 'err')
      return
    }
    try {
      const body: ModeBody = { mode: mode }
      await ApiClient.post('/api/mode', body)
      toast('已切换到' + (mode === 'safe' ? '安全' : '默认') + '模式并重启代理', 'ok')
      await this.refresh()
    } catch (e) {
      toast('切换失败：' + (e as Error).message, 'err')
    }
  }

  private async toggleServer(): Promise<void> {
    if (this.busy) {
      return
    }
    this.busy = true
    try {
      if (this.running) {
        await ApiClient.post('/api/stop')
        toast('代理服务已停止（核心进程仍在，可随时再启动）', 'ok')
      } else {
        const body: ActionBody = { action: 'start' }
        await ApiClient.post('/api/server', body)
        toast('代理服务已启动', 'ok')
      }
      await this.refresh()
    } catch (e) {
      toast((this.running ? '停止' : '启动') + '失败：' + (e as Error).message, 'err')
    } finally {
      this.busy = false
    }
  }

  private async restartServer(): Promise<void> {
    try {
      const body: ActionBody = { action: 'restart' }
      await ApiClient.post('/api/server', body)
      toast('代理服务已重启', 'ok')
      await this.refresh()
    } catch (e) {
      toast('失败：' + (e as Error).message, 'err')
    }
  }

  private async restartApp(): Promise<void> {
    try {
      await ApiClient.post('/api/restart')
      toast('应用正在重启，约 3 秒后恢复', 'ok')
    } catch (e) {
      toast('失败：' + (e as Error).message, 'err')
    }
  }

  private async downloadRemote(): Promise<void> {
    try {
      const body: ActionBody = { action: 'download' }
      await ApiClient.post('/api/remote-config', body)
      toast('已重新拉取远程配置', 'ok')
    } catch (e) {
      toast('拉取失败：' + (e as Error).message, 'err')
    }
  }

  private async togglePlugin(index: number, enabled: boolean): Promise<void> {
    const keyName: string = this.pluginKeys[index]
    if (!keyName) {
      return
    }
    try {
      const body: PluginBody = { key: keyName, enabled: enabled }
      await ApiClient.post('/api/plugin', body)
      toast('插件 ' + keyName + ' 已' + (enabled ? '开启' : '关闭'), 'ok')
      await this.refresh()
    } catch (e) {
      toast('操作失败：' + (e as Error).message, 'err')
      await this.refresh()
    }
  }

  build() {
    Scroll() {
      Column({ space: 14 }) {
        PageHeader({ title: '首页', subtitle: '模式选择、代理服务开关、插件开关' })

        Text(this.modeNote)
          .fontSize(12)
          .fontColor(COL_WARN)
          .backgroundColor('#FF2A2418')
          .border({ width: 1, color: '#FF5E4723' })
          .borderRadius(8)
          .padding(10)
          .width('100%')

        if (this.caTrusted === false) {
          Row({ space: 8 }) {
            Text('根证书尚未被系统信任，HTTPS 站点会报证书不受信任。')
              .fontSize(12)
              .fontColor(COL_WARN)
              .layoutWeight(1)
            Button('查看安装步骤 →')
              .fontSize(12)
              .backgroundColor(COL_ACCENT_SOFT)
              .fontColor(COL_ACCENT)
              .onClick(() => this.onOpenCaGuide())
          }
          .width('100%')
          .padding(10)
          .backgroundColor('#FF2A2418')
          .border({ width: 1, color: '#FF5E4723' })
          .borderRadius(8)
        }

        // 概览卡片（两列网格）
        Flex({ wrap: FlexWrap.Wrap, justifyContent: FlexAlign.SpaceBetween }) {
          ForEach(this.cards, (card: CardData) => {
            Column({ space: 4 }) {
              Text(card.label).fontSize(12).fontColor(COL_MUTE)
              Text(card.value)
                .fontSize(18)
                .fontWeight(FontWeight.Medium)
                .fontColor(card.kind === 'accent' ? COL_ACCENT : badgeColor(card.kind))
              Text(card.sub)
                .fontSize(11)
                .fontColor(COL_MUTE)
                .maxLines(1)
                .textOverflow({ overflow: TextOverflow.Ellipsis })
            }
            .alignItems(HorizontalAlign.Start)
            .padding(14)
            .width('48%')
            .backgroundColor(COL_CARD)
            .border({ width: 1, color: COL_LINE })
            .borderRadius(10)
            .margin({ bottom: 10 })
          }, (card: CardData, index: number) => index.toString())
        }
        .width('100%')

        SettingCard({ title: '运行模式' }) {
          Column({ space: 10 }) {
            Row() {
              Column({ space: 2 }) {
                Text('代理服务')
                  .fontSize(13)
                  .fontColor(COL_TEXT)
                Text('对应上游首页主开关（server.enabled）：可随时停止/启动')
                  .fontSize(11)
                  .fontColor(COL_MUTE)
              }
              .layoutWeight(1)
              .alignItems(HorizontalAlign.Start)

              Button(this.running ? '停止代理' : '启动代理')
                .fontSize(13)
                .backgroundColor(this.running ? COL_ERR : COL_ACCENT)
                .fontColor('#FFFFFFFF')
                .enabled(!this.busy)
                .onClick(() => this.toggleServer())
            }
            .width('100%')
            .padding({ top: 6, bottom: 6 })
            .border({ width: { bottom: 1 }, color: COL_LINE })

            Row({ space: 8 }) {
              Column({ space: 2 }) {
                Text('模式选择')
                  .fontSize(13)
                  .fontColor(COL_TEXT)
                Text('安全 = 关拦截 + 开测速；默认 = 开拦截 + 开测速；增强需解锁')
                  .fontSize(11)
                  .fontColor(COL_MUTE)
              }
              .layoutWeight(1)
              .alignItems(HorizontalAlign.Start)

              Button('安全模式')
                .fontSize(12)
                .backgroundColor(this.mode === 'safe' ? COL_ACCENT : COL_CARD)
                .fontColor(this.mode === 'safe' ? '#FFFFFFFF' : COL_DIM)
                .onClick(() => this.switchMode('safe'))
              Button('默认模式')
                .fontSize(12)
                .backgroundColor(this.mode === 'default' ? COL_ACCENT : COL_CARD)
                .fontColor(this.mode === 'default' ? '#FFFFFFFF' : COL_DIM)
                .onClick(() => this.switchMode('default'))
              Button('增强模式')
                .fontSize(12)
                .backgroundColor(COL_CARD)
                .fontColor(COL_MUTE)
                .onClick(() => this.switchMode('ow'))
            }
            .width('100%')
            .padding({ top: 6, bottom: 6 })
            .border({ width: { bottom: 1 }, color: COL_LINE })

            Flex({ wrap: FlexWrap.Wrap }) {
              Button('重启代理服务').fontSize(12).backgroundColor(COL_CARD).fontColor(COL_TEXT)
                .margin({ right: 8, bottom: 8 }).onClick(() => this.restartServer())
              Button('重启整个应用').fontSize(12).backgroundColor(COL_CARD).fontColor(COL_TEXT)
                .margin({ right: 8, bottom: 8 }).onClick(() => this.restartApp())
              Button('重新拉取远程配置').fontSize(12).backgroundColor(COL_CARD).fontColor(COL_TEXT)
                .margin({ right: 8, bottom: 8 }).onClick(() => this.downloadRemote())
              Button('退出并关闭全部服务').fontSize(12).backgroundColor('#FF4A2B2B').fontColor('#FFFFB4B4')
                .margin({ right: 8, bottom: 8 }).onClick(() => this.onQuit())
            }
            .width('100%')
          }
        }

        SettingCard({ title: '插件开关' }) {
          Column() {
            if (this.pluginRows.length === 0) {
              Text('加载中…').fontSize(12).fontColor(COL_MUTE)
            } else {
              ForEach(this.pluginRows, (name: string, index: number) => {
                Row() {
                  Column({ space: 2 }) {
                    Text(name)
                      .fontSize(13)
                      .fontColor(COL_TEXT)
                    Text('运行中：' + (this.pluginRunning[index] ? '是' : '否'))
                      .fontSize(11)
                      .fontColor(COL_MUTE)
                  }
                  .layoutWeight(1)
                  .alignItems(HorizontalAlign.Start)

                  Toggle({ type: ToggleType.Switch, isOn: this.pluginEnabled[index] })
                    .enabled(!this.pluginLocked[index])
                    .onChange((isOn: boolean) => {
                      this.togglePlugin(index, isOn)
                    })
                }
                .width('100%')
                .padding({ top: 8, bottom: 8 })
                .border({ width: { bottom: 1 }, color: COL_LINE })
              }, (name: string, index: number) => index.toString())
            }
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
