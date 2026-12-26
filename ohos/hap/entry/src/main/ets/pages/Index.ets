import { ApiClient, toast } from '../common/ApiClient'
import { COL_ACCENT, COL_ACCENT_SOFT, COL_BG, COL_CARD, COL_DIM, COL_ERR, COL_LINE, COL_MUTE, COL_OK, COL_SOFT, COL_TEXT } from '../common/UI'
import { HomePage } from './HomePage'
import { ServerPage } from './ServerPage'
import { PluginPage } from './PluginPage'
import { ServiceGroupPage, ProxyPage, TrafficPage, GithubStatusPage, SettingPage, HelpPage } from './SimplePages'
import { CaGuideOverlay } from './CaGuide'

interface MenuItem {
  key: string
  title: string
  page: string
  plugin: string
  group: string
}

const MENU: MenuItem[] = [
  { key: 'index', title: '首页', page: 'index', plugin: '', group: '' },
  { key: 'server', title: '加速服务', page: 'server', plugin: '', group: '' },
  { key: 'service-group', title: '服务分组', page: 'service-group', plugin: '', group: '' },
  { key: 'proxy', title: '系统代理', page: 'proxy', plugin: '', group: '' },
  { key: 'traffic', title: '日志与流量', page: 'traffic', plugin: '', group: '' },
  { key: 'github-status', title: 'GitHub状态监控', page: 'github-status', plugin: '', group: '' },
  { key: 'setting', title: '设置', page: 'setting', plugin: '', group: '设置' },
  { key: 'help', title: '帮助中心', page: 'help', plugin: '', group: '' },
  { key: 'plugin-node', title: 'NPM加速', page: 'plugin', plugin: 'node', group: '应用' },
  { key: 'plugin-git', title: 'Git.exe代理', page: 'plugin', plugin: 'git', group: '' },
  { key: 'plugin-pip', title: 'PIP加速', page: 'plugin', plugin: 'pip', group: '' },
  { key: 'plugin-xget', title: 'Xget 加速', page: 'plugin', plugin: 'xget', group: '' },
  { key: 'plugin-free-eye', title: '网络检测', page: 'plugin', plugin: 'free-eye', group: '' },
  { key: 'plugin-web-diagnostics', title: '网页诊断', page: 'plugin', plugin: 'web-diagnostics', group: '' },
  { key: 'plugin-share', title: 'P2P节点分享', page: 'plugin', plugin: 'share', group: '' },
  { key: 'plugin-overwall', title: '增强功能', page: 'plugin', plugin: 'overwall', group: '' }
]

@Entry
@Component
struct Index {
  @State pageKey: string = 'index'
  @State pluginKey: string = ''
  @State tick: number = 0
  @State connected: boolean = true
  @State showCaGuide: boolean = false
  @State showQuitConfirm: boolean = false
  @State serviceStopped: boolean = false
  @State quitting: boolean = false

  private timer: number = -1

  aboutToAppear(): void {
    this.probe()
    this.timer = setInterval(() => {
      this.probe()
      this.tick += 1
    }, 4000)
  }

  aboutToDisappear(): void {
    if (this.timer >= 0) {
      clearInterval(this.timer)
    }
  }

  private async probe(): Promise<void> {
    try {
      await ApiClient.get('/api/status')
      this.connected = true
    } catch (e) {
      this.connected = false
    }
  }

  private navigate(item: MenuItem): void {
    this.pageKey = item.key
    this.pluginKey = item.plugin
    if (item.page === 'index' || item.page === 'traffic' || item.page === 'proxy') {
      this.tick += 1
    }
  }

  private async quit(): Promise<void> {
    this.quitting = true
    try {
      await ApiClient.post('/api/quit')
    } catch (e) {
      // 服务关闭时连接可能先断开，属正常
    }
    this.quitting = false
    this.showQuitConfirm = false
    this.serviceStopped = true
  }

  @Builder
  ContentView() {
    if (this.pageKey === 'index') {
      HomePage({ tick: this.tick, onQuit: () => { this.showQuitConfirm = true }, onOpenCaGuide: () => { this.showCaGuide = true } })
    } else if (this.pageKey === 'server') {
      ServerPage()
    } else if (this.pageKey === 'service-group') {
      ServiceGroupPage()
    } else if (this.pageKey === 'proxy') {
      ProxyPage({ tick: this.tick, onOpenCaGuide: () => { this.showCaGuide = true } })
    } else if (this.pageKey === 'traffic') {
      TrafficPage({ tick: this.tick })
    } else if (this.pageKey === 'github-status') {
      GithubStatusPage()
    } else if (this.pageKey === 'setting') {
      SettingPage()
    } else if (this.pageKey === 'help') {
      HelpPage()
    } else if (this.pageKey.startsWith('plugin-')) {
      PluginPage({ pluginKey: this.pluginKey })
    }
  }

  build() {
    Stack() {
      Row() {
        // 左侧导航
        Column() {
          Column({ space: 4 }) {
            Text('DevSidecar').fontSize(17).fontWeight(FontWeight.Bold).fontColor(COL_TEXT)
            Text('鸿蒙 PC 控制台').fontSize(11).fontColor(COL_MUTE)
          }
          .width('100%')
          .alignItems(HorizontalAlign.Start)
          .padding({ left: 18, right: 18, top: 18, bottom: 14 })
          .border({ width: { bottom: 1 }, color: COL_LINE })

          Scroll() {
            Column({ space: 2 }) {
              ForEach(MENU, (item: MenuItem, idx: number) => {
                if (item.group.length > 0) {
                  Text(item.group)
                    .fontSize(11)
                    .fontColor(COL_MUTE)
                    .padding({ left: 10, top: 14, bottom: 4 })
                    .width('100%')
                }
                Row({ space: 8 }) {
                  Column()
                    .width(6)
                    .height(6)
                    .borderRadius(3)
                    .backgroundColor(this.pageKey === item.key ? COL_ACCENT : COL_MUTE)
                  Text(item.title)
                    .fontSize(13)
                    .fontColor(this.pageKey === item.key ? '#FFCFE0FF' : COL_DIM)
                    .fontWeight(this.pageKey === item.key ? FontWeight.Medium : FontWeight.Normal)
                }
                .width('100%')
                .padding({ left: 10, right: 10, top: 8, bottom: 8 })
                .borderRadius(8)
                .backgroundColor(this.pageKey === item.key ? COL_ACCENT_SOFT : Color.Transparent)
                .onClick(() => this.navigate(item))
              }, (item: MenuItem, idx: number) => item.key)
            }
            .width('100%')
            .padding({ bottom: 20 })
          }
          .layoutWeight(1)
          .width('100%')
          .scrollBar(BarState.Off)

          // 底部核心连接状态
          Row({ space: 6 }) {
            Column()
              .width(6)
              .height(6)
              .borderRadius(3)
              .backgroundColor(this.connected ? COL_OK : COL_ERR)
            Text(this.connected ? '核心桥接已连接' : '核心未启动')
              .fontSize(11)
              .fontColor(this.connected ? COL_DIM : COL_ERR)
          }
          .width('100%')
          .padding({ left: 18, right: 18, top: 10, bottom: 12 })
          .border({ width: { top: 1 }, color: COL_LINE })
        }
        .width(216)
        .height('100%')
        .backgroundColor(COL_SOFT)
        .border({ width: { right: 1 }, color: COL_LINE })

        // 右侧内容
        Column() {
          if (!this.connected) {
            Row({ space: 10 }) {
              Text('未检测到核心代理服务（127.0.0.1:31183）。请先在鸿蒙终端启动核心：cd ohos && sh start-all.sh')
                .fontSize(12).fontColor(COL_ERR).layoutWeight(1)
              Button('重试').fontSize(12).backgroundColor(COL_CARD).fontColor(COL_TEXT)
                .onClick(() => this.probe())
            }
            .width('100%')
            .padding(10)
            .backgroundColor('#FF2E1A1A')
            .border({ width: 1, color: '#FF6B2B2B' })
            .borderRadius(8)
          }
          this.ContentView()
        }
        .layoutWeight(1)
        .height('100%')
        .backgroundColor(COL_BG)
      }
      .width('100%')
      .height('100%')

      if (this.showCaGuide) {
        CaGuideOverlay({ onClose: () => { this.showCaGuide = false } })
      }

      if (this.showQuitConfirm) {
        Column() {
          Column({ space: 12 }) {
            Text('退出并关闭全部服务')
              .fontSize(15).fontWeight(FontWeight.Medium).fontColor(COL_TEXT)
            Text('将停止核心代理（31181 / 31183），所有进程都会退出。之后需要重新运行启动脚本才能再次使用。')
              .fontSize(12).fontColor(COL_DIM)
            Row({ space: 8 }) {
              Button('确认退出').fontSize(12).backgroundColor('#FF4A2B2B').fontColor('#FFFFB4B4')
                .enabled(!this.quitting).onClick(() => this.quit())
              Button('取消').fontSize(12).backgroundColor(COL_CARD).fontColor(COL_TEXT)
                .onClick(() => { this.showQuitConfirm = false })
            }
          }
          .width(440)
          .padding(20)
          .backgroundColor(COL_CARD)
          .border({ width: 1, color: COL_LINE })
          .borderRadius(12)
        }
        .width('100%').height('100%')
        .justifyContent(FlexAlign.Center)
        .backgroundColor('#8C000000')
        .onClick(() => { this.showQuitConfirm = false })
      }

      if (this.serviceStopped) {
        Column({ space: 8 }) {
          Text('服务已停止').fontSize(19).fontWeight(FontWeight.Bold).fontColor(COL_TEXT)
          Text('核心代理已关闭，可关闭本应用窗口。')
            .fontSize(13).fontColor(COL_DIM)
          Button('重新启动核心')
            .fontSize(12).backgroundColor(COL_ACCENT).fontColor('#FFFFFFFF')
            .onClick(async () => {
              try {
                await ApiClient.post('/api/restart')
                this.serviceStopped = false
                toast('已触发核心重启，约 3 秒后恢复', 'ok')
              } catch (e) {
                toast('重启失败：' + (e as Error).message, 'err')
              }
            })
        }
        .width('100%').height('100%')
        .justifyContent(FlexAlign.Center)
        .backgroundColor(COL_BG)
      }
    }
    .width('100%')
    .height('100%')
  }
}
