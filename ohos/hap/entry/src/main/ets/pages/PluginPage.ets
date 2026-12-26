import { ApiClient, asArr, asBool, asNum, asObj, asStr, getPath, parseJsonOrNull, toast, TestBody } from '../common/ApiClient'
import { COL_ACCENT, COL_BG, COL_CARD, COL_DIM, COL_MUTE, COL_TEXT, PageHeader, SettingCard, JsonEditor, SwitchRow, TextFieldRow } from '../common/UI'

interface PluginField {
  path: string
  label: string
  kind: string // bool | text | number | json
}

interface PluginMeta {
  key: string
  title: string
  desc: string
  fields: PluginField[]
  action?: string
  diag?: boolean
}

const PLUGINS: PluginMeta[] = [
  {
    key: 'node', title: 'NPM加速', desc: '对应上游 plugin/node：改写 npm/yarn 的 registry 与代理环境变量',
    fields: [
      { path: 'plugin.node.enabled', label: '启用', kind: 'bool' },
      { path: 'plugin.node.setting.registry', label: 'npm registry', kind: 'text' },
      { path: 'plugin.node.setting.yarnRegistry', label: 'yarn registry', kind: 'text' },
      { path: 'plugin.node.setting.command', label: 'npm 命令', kind: 'text' },
      { path: 'plugin.node.setting.strict-ssl', label: '关闭 strict-ssl', kind: 'bool' },
      { path: 'plugin.node.setting.cafile', label: 'cafile 指向根证书', kind: 'bool' },
      { path: 'plugin.node.setting.NODE_EXTRA_CA_CERTS', label: '设置 NODE_EXTRA_CA_CERTS', kind: 'bool' },
      { path: 'plugin.node.setting.NODE_TLS_REJECT_UNAUTHORIZED', label: '设置 NODE_TLS_REJECT_UNAUTHORIZED', kind: 'bool' },
      { path: 'plugin.node.startup.variables', label: '镜像变量设置', kind: 'bool' },
      { path: 'plugin.node.setting.envVariables', label: '额外环境变量', kind: 'json' }
    ]
  },
  {
    key: 'git', title: 'Git.exe代理', desc: '对应上游 plugin/git：写入 git 的 http.proxy / https.proxy 全局配置',
    fields: [
      { path: 'plugin.git.enabled', label: '启用', kind: 'bool' },
      { path: 'plugin.git.setting.sslVerify', label: '关闭 SSL 校验', kind: 'bool' },
      { path: 'plugin.git.setting.noProxyUrls', label: '不代理的地址', kind: 'json' }
    ]
  },
  {
    key: 'pip', title: 'PIP加速', desc: '对应上游 plugin/pip：设置 pip 的 index-url 与 trusted-host',
    fields: [
      { path: 'plugin.pip.enabled', label: '启用', kind: 'bool' },
      { path: 'plugin.pip.setting.registry', label: 'index-url', kind: 'text' },
      { path: 'plugin.pip.setting.trustedHost', label: 'trusted-host', kind: 'text' },
      { path: 'plugin.pip.setting.command', label: 'pip 命令', kind: 'text' }
    ]
  },
  {
    key: 'xget', title: 'Xget 加速', desc: '对应上游 plugin/xget：配置 Xget 实例地址与 Cloudflare Access 客户端 ID',
    fields: [
      { path: 'plugin.xget.enabled', label: '启用', kind: 'bool' },
      { path: 'plugin.xget.setting.instanceUrl', label: '实例地址', kind: 'text' },
      { path: 'plugin.xget.setting.cfAccessClientId', label: 'CF Access Client ID', kind: 'text' }
    ]
  },
  {
    key: 'free-eye', title: '网络检测', desc: '对应上游 plugin/free-eye：对多个目标做连通性检测',
    fields: [{ path: 'plugin.free_eye.enabled', label: '启用', kind: 'bool' }],
    action: '开始检测'
  },
  {
    key: 'web-diagnostics', title: '网页诊断', desc: '对应上游「网页诊断」页：追踪单个 URL 的加载过程',
    fields: [],
    diag: true
  },
  {
    key: 'share', title: 'P2P节点分享', desc: '对应上游 plugin/p2p：境内节点互连（TLS 1.3 + CONNECT）；出墙仍走 DS 原有加速',
    fields: [
      { path: 'plugin.share.enabled', label: '启用P2P节点分享', kind: 'bool' },
      { path: 'plugin.share.setting.listenHost', label: '监听地址', kind: 'text' },
      { path: 'plugin.share.setting.listenPort', label: '监听端口', kind: 'number' },
      { path: 'plugin.share.setting.name', label: '节点备注', kind: 'text' },
      { path: 'plugin.share.setting.token', label: 'Token', kind: 'text' },
      { path: 'plugin.share.setting.useUpnp', label: '使用 UPnP 映射端口', kind: 'bool' },
      { path: 'plugin.share.setting.peers', label: '节点列表', kind: 'json' }
    ]
  },
  {
    key: 'overwall', title: '增强功能', desc: '对应上游 plugin/overwall：把指定域名转发到远程代理服务器。需要 setting.json 里 overwall=true 才允许启用，此移植版始终保持关闭。',
    fields: [
      { path: 'plugin.overwall.enabled', label: '启用增强功能', kind: 'bool' },
      { path: 'plugin.overwall.setting.pac.autoUpdate', label: '自动更新 PAC', kind: 'bool' },
      { path: 'plugin.overwall.setting.pac.pacFileUpdateUrl', label: '远程PAC文件', kind: 'text' },
      { path: 'plugin.overwall.targets', label: '自定义域名（走梯子的域名）', kind: 'json' },
      { path: 'plugin.overwall.setting.pac', label: 'PAC 配置', kind: 'json' }
    ]
  }
]

@Component
export struct PluginPage {
  @Prop pluginKey: string = 'node'
  @State meta: PluginMeta | null = null
  @State values: string[] = []
  @State boolValues: boolean[] = []
  @State resultLines: string[] = []
  @State busy: boolean = false

  aboutToAppear(): void {
    this.load()
  }

  private async load(): Promise<void> {
    let found: PluginMeta | null = null
    for (const m of PLUGINS) {
      if (m.key === this.pluginKey) {
        found = m
      }
    }
    this.meta = found
    if (found === null) {
      return
    }
    try {
      const body: Record<string, Object> = await ApiClient.get('/api/config')
      const cfg: Record<string, Object> = asObj(body.config)
      const vals: string[] = []
      const bools: boolean[] = []
      for (const f of found.fields) {
        const raw: Object = getPath(cfg, f.path)
        if (f.kind === 'json') {
          vals.push(JSON.stringify(raw === undefined || raw === null ? {} : raw, null, 2))
          bools.push(false)
        } else if (f.kind === 'bool') {
          vals.push('')
          bools.push(asBool(raw))
        } else {
          vals.push(raw === undefined || raw === null ? '' : asStr(raw))
          bools.push(false)
        }
      }
      this.values = vals
      this.boolValues = bools
    } catch (e) {
      toast('读取配置失败：' + (e as Error).message, 'err')
    }
  }

  private async saveField(index: number, value: Object): Promise<void> {
    if (this.meta === null) {
      return
    }
    const f: PluginField = this.meta.fields[index]
    let v: Object = value
    if (f.kind === 'json') {
      const parsed: Object | null = parseJsonOrNull(asStr(value))
      if (parsed === null) {
        toast('JSON 解析失败：' + f.path, 'err')
        return
      }
      v = parsed
    } else if (f.kind === 'number') {
      v = asNum(value, 0)
    }
    try {
      await ApiClient.patch(f.path, v, false)
    } catch (e) {
      toast('保存失败：' + (e as Error).message, 'err')
      await this.load()
    }
  }

  private async runTest(): Promise<void> {
    this.busy = true
    this.resultLines = ['检测中…']
    try {
      const req: TestBody = { urls: ['https://registry.npmmirror.com/vue', 'https://github.com', 'https://www.baidu.com'] }
      const body: Record<string, Object> = await ApiClient.post('/api/test', req)
      const lines: string[] = []
      for (const item of asArr(body.results)) {
        const r: Record<string, Object> = asObj(item)
        lines.push((asBool(r.ok) ? '成功 ' : '失败 ') + asStr(r.url) + '  ' + asNum(r.time).toFixed(2) + 's' + (asStr(r.error) ? ' · ' + asStr(r.error) : ''))
      }
      this.resultLines = lines
    } catch (e) {
      this.resultLines = ['检测失败：' + (e as Error).message]
    } finally {
      this.busy = false
    }
  }

  build() {
    Scroll() {
      Column({ space: 14 }) {
        if (this.meta !== null) {
          PageHeader({ title: this.meta.title, subtitle: this.meta.desc })
          SettingCard({ title: this.meta.title + ' 配置' }) {
            Column({ space: 4 }) {
              ForEach(this.meta.fields, (f: PluginField, index: number) => {
                if (f.kind === 'bool') {
                  SwitchRow({
                    label: f.label,
                    keyPath: f.path,
                    checked: this.boolValues[index],
                    onChange: (v: boolean) => {
                      this.boolValues[index] = v
                      this.boolValues = this.boolValues.slice()
                      this.saveField(index, v)
                    }
                  })
                } else if (f.kind === 'json') {
                  JsonEditor({
                    label: f.label,
                    keyPath: f.path,
                    value: this.values[index],
                    onChange: (v: string) => {
                      this.values[index] = v
                      this.values = this.values.slice()
                    }
                  })
                  Button('保存 ' + f.label)
                    .fontSize(11).backgroundColor(COL_CARD).fontColor(COL_TEXT)
                    .onClick(() => this.saveField(index, this.values[index]))
                } else {
                  TextFieldRow({
                    label: f.label,
                    keyPath: f.path,
                    value: this.values[index],
                    numeric: f.kind === 'number',
                    onChange: (v: string) => {
                      this.values[index] = v
                      this.values = this.values.slice()
                      this.saveField(index, v)
                    }
                  })
                }
              }, (f: PluginField, index: number) => index.toString())

              if (this.meta.action !== undefined) {
                Button(this.meta.action)
                  .fontSize(13).backgroundColor(COL_ACCENT).fontColor('#FFFFFFFF')
                  .enabled(!this.busy)
                  .margin({ top: 12 })
                  .onClick(() => this.runTest())
                Column({ space: 4 }) {
                  ForEach(this.resultLines, (line: string, idx: number) => {
                    Text(line).fontSize(12).fontColor(COL_DIM)
                  }, (line: string, idx: number) => idx.toString())
                }
                .width('100%')
                .alignItems(HorizontalAlign.Start)
              }

              if (this.meta.diag === true) {
                Text('网页诊断依赖 Chromium DevTools 协议（api.diagnostics），属于 Electron 壳层能力，鸿蒙 HAP 无法提供同等实现。可改用「加速服务 → IP测速」与「日志与流量」定位问题。')
                  .fontSize(12).fontColor(COL_MUTE).margin({ top: 10 })
              }
            }
            .width('100%')
          }
        } else {
          Text('未知插件').fontSize(14).fontColor(COL_MUTE)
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
