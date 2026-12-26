import { common } from '@kit.AbilityKit'
import { fileIo } from '@kit.CoreFileKit'
import { ApiClient, asStr, copyText, getPath, toast } from '../common/ApiClient'
import { COL_ACCENT, COL_CARD, COL_DIM, COL_LINE, COL_MUTE, COL_OK, COL_TEXT, COL_WARN } from '../common/UI'

@Component
export struct CaGuideOverlay {
  onClose: () => void = () => {}
  @State certPath: string = '—'
  @State statusText: string = '正在检测…'
  @State statusColor: string = COL_MUTE
  @State detail: string = ''

  aboutToAppear(): void {
    this.check()
  }

  private async check(): Promise<void> {
    try {
      const st: Record<string, Object> = await ApiClient.get('/api/status')
      this.certPath = asStr(getPath(st, 'local.certPath'), '—')
    } catch (e) {
      // 忽略
    }
    try {
      const d: Record<string, Object> = await ApiClient.get('/api/ca-trust')
      this.detail = asStr(d.detail)
      this.certPath = asStr(d.certPath, this.certPath)
      if (d.trusted === true) {
        this.statusText = '当前状态：已信任，无需再安装。'
        this.statusColor = COL_OK
      } else if (d.trusted === false) {
        this.statusText = '当前状态：尚未信任。' + this.detail
        this.statusColor = COL_WARN
      } else {
        this.statusText = '当前状态：' + (this.detail || '未知')
        this.statusColor = COL_MUTE
      }
    } catch (e) {
      this.statusText = '检测失败：' + (e as Error).message
      this.statusColor = COL_WARN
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
      toast(ok ? '证书已保存到应用目录并复制路径，请按步骤安装' : '证书已保存到 ' + outPath, 'ok')
    } catch (e) {
      toast('导出证书失败：' + (e as Error).message, 'err')
    }
  }

  build() {
    Stack({ alignContent: Alignment.End }) {
      // 遮罩
      Column()
        .width('100%')
        .height('100%')
        .backgroundColor('#8C000000')
        .onClick(() => this.onClose())

      // 右侧抽屉
      Column({ space: 12 }) {
        Row() {
          Text('安装根证书')
            .fontSize(16)
            .fontWeight(FontWeight.Medium)
            .fontColor(COL_TEXT)
            .layoutWeight(1)
          Button('关闭')
            .fontSize(12)
            .backgroundColor(COL_CARD)
            .fontColor(COL_TEXT)
            .onClick(() => this.onClose())
        }
        .width('100%')
        .padding({ bottom: 12 })
        .border({ width: { bottom: 1 }, color: COL_LINE })

        Text('本应用在非「安全模式」下必须安装和信任 CA 根证书，该证书是应用启动时本地随机生成的。')
          .fontSize(12).fontColor(COL_TEXT)

        Text(this.statusText)
          .fontSize(12).fontColor(this.statusColor)
          .backgroundColor(COL_CARD)
          .border({ width: 1, color: COL_LINE })
          .borderRadius(8)
          .padding(10)
          .width('100%')

        Text('鸿蒙 PC 安装步骤')
          .fontSize(13).fontWeight(FontWeight.Medium).fontColor(COL_TEXT)
        Text('1. 点下方「导出根证书」保存到应用目录（完整路径见下方，可全选复制）。\n' +
          '2. 打开 系统设置 → 隐私与安全 → 证书管理（不同版本也可能在「更多安全设置 → 加密和凭据 → 受信任的凭据」）。\n' +
          '3. 选择「安装证书」→ 类型选 CA 证书 → 选中 dev-sidecar.ca.crt。\n' +
          '4. 确认「信任 / 始终信任」；回到本页点「我已完成，重新检测」。')
          .fontSize(12).fontColor(COL_DIM).width('100%')

        Text(this.certPath)
          .fontSize(11).fontColor(COL_TEXT).fontFamily('monospace')
          .backgroundColor('#FF10141B')
          .border({ width: 1, color: COL_LINE })
          .borderRadius(6)
          .padding(8)
          .width('100%')

        Flex({ wrap: FlexWrap.Wrap }) {
          Button('导出根证书').fontSize(12).backgroundColor(COL_ACCENT).fontColor('#FFFFFFFF')
            .margin({ right: 8, bottom: 8 }).onClick(() => this.exportCert())
          Button('复制证书路径').fontSize(12).backgroundColor(COL_CARD).fontColor(COL_TEXT)
            .margin({ right: 8, bottom: 8 }).onClick(async () => {
              const ok: boolean = await copyText(this.certPath)
              toast(ok ? '已复制证书路径' : '复制失败，请手动选中上方路径复制', ok ? 'ok' : 'err')
            })
          Button('我已完成，重新检测').fontSize(12).backgroundColor(COL_CARD).fontColor(COL_TEXT)
            .margin({ right: 8, bottom: 8 }).onClick(() => this.check())
        }

        Text('浏览器可能仍需单独导入：Chrome / Edge / Chromium → 管理证书 → 受信任的根证书颁发机构 → 导入；Firefox → 证书 → 证书颁发机构 → 导入。')
          .fontSize(11).fontColor(COL_MUTE).width('100%')
      }
      .width(560)
      .height('100%')
      .padding(20)
      .backgroundColor('#FF161A21')
      .border({ width: { left: 1 }, color: COL_LINE })
      .alignItems(HorizontalAlign.Start)
    }
    .width('100%')
    .height('100%')
  }
}
