// 与 ohos/gui 旧版控制台一致的深色主题与通用组件
export const COL_BG: string = '#FF0F1115'
export const COL_SOFT: string = '#FF161A21'
export const COL_CARD: string = '#FF1B2029'
export const COL_HOVER: string = '#FF232936'
export const COL_LINE: string = '#FF2A3140'
export const COL_TEXT: string = '#FFE6E9EF'
export const COL_DIM: string = '#FF98A2B3'
export const COL_MUTE: string = '#FF6B7689'
export const COL_ACCENT: string = '#FF4F8CFF'
export const COL_ACCENT_SOFT: string = '#264F8CFF'
export const COL_OK: string = '#FF35C08A'
export const COL_WARN: string = '#FFE8A33D'
export const COL_ERR: string = '#FFEF5F5F'

export interface BadgeInfo {
  text: string
  kind: string // ok | off | warn | err
}

export function badgeColor(kind: string): string {
  if (kind === 'ok') {
    return COL_OK
  }
  if (kind === 'warn') {
    return COL_WARN
  }
  if (kind === 'err') {
    return COL_ERR
  }
  return COL_MUTE
}

@Component
export struct SettingCard {
  @Prop title: string = ''
  @Prop hint: string = ''
  @BuilderParam content: () => void

  build() {
    Column({ space: 8 }) {
      Text(this.title)
        .fontSize(15)
        .fontWeight(FontWeight.Medium)
        .fontColor(COL_TEXT)
      if (this.hint.length > 0) {
        Text(this.hint)
          .fontSize(12)
          .fontColor(COL_MUTE)
      }
      this.content()
    }
    .width('100%')
    .alignItems(HorizontalAlign.Start)
    .padding(16)
    .backgroundColor(COL_CARD)
    .border({ width: 1, color: COL_LINE })
    .borderRadius(10)
  }
}

@Component
export struct SwitchRow {
  @Prop label: string = ''
  @Prop keyPath: string = ''
  @Prop checked: boolean = false
  @Prop disabled: boolean = false
  onChange: (checked: boolean) => void = () => {}

  build() {
    Row() {
      Column({ space: 2 }) {
        Text(this.label)
          .fontSize(13)
          .fontColor(COL_TEXT)
        if (this.keyPath.length > 0) {
          Text(this.keyPath)
            .fontSize(11)
            .fontColor(COL_MUTE)
        }
      }
      .alignItems(HorizontalAlign.Start)
      .layoutWeight(1)

      Toggle({ type: ToggleType.Switch, isOn: this.checked })
        .enabled(!this.disabled)
        .onChange((isOn: boolean) => {
          this.onChange(isOn)
        })
    }
    .width('100%')
    .padding({ top: 8, bottom: 8 })
    .border({ width: { bottom: 1 }, color: COL_LINE })
  }
}

@Component
export struct TextFieldRow {
  @Prop label: string = ''
  @Prop keyPath: string = ''
  @Prop value: string = ''
  @Prop numeric: boolean = false
  onChange: (value: string) => void = () => {}

  build() {
    Row() {
      Column({ space: 2 }) {
        Text(this.label)
          .fontSize(13)
          .fontColor(COL_TEXT)
        if (this.keyPath.length > 0) {
          Text(this.keyPath)
            .fontSize(11)
            .fontColor(COL_MUTE)
        }
      }
      .alignItems(HorizontalAlign.Start)
      .layoutWeight(1)

      TextInput({ text: this.value })
        .type(this.numeric ? InputType.Number : InputType.Normal)
        .fontSize(13)
        .fontColor(COL_TEXT)
        .backgroundColor('#FF10141B')
        .width(280)
        .onChange((v: string) => {
          this.onChange(v)
        })
    }
    .width('100%')
    .padding({ top: 8, bottom: 8 })
    .border({ width: { bottom: 1 }, color: COL_LINE })
  }
}

@Component
export struct JsonEditor {
  @Prop label: string = ''
  @Prop keyPath: string = ''
  @Prop hint: string = ''
  @Prop value: string = ''
  onChange: (value: string) => void = () => {}

  build() {
    Column({ space: 6 }) {
      Text(this.label)
        .fontSize(13)
        .fontColor(COL_TEXT)
      if (this.keyPath.length > 0) {
        Text(this.keyPath)
          .fontSize(11)
          .fontColor(COL_MUTE)
      }
      TextArea({ text: this.value })
        .fontSize(12)
        .fontColor(COL_TEXT)
        .backgroundColor('#FF10141B')
        .width('100%')
        .height(180)
        .onChange((v: string) => {
          this.onChange(v)
        })
      if (this.hint.length > 0) {
        Text(this.hint)
          .fontSize(11)
          .fontColor(COL_MUTE)
      }
    }
    .width('100%')
    .alignItems(HorizontalAlign.Start)
    .padding({ top: 10, bottom: 10 })
  }
}

/** 简单的字符串行编辑器，用于域名列表 / 测速域名等 */
@Component
export struct StringListEditor {
  @Prop title: string = ''
  @Prop placeholder: string = ''
  @Prop rows: string[] = []
  onChange: (rows: string[]) => void = () => {}

  build() {
    Column({ space: 6 }) {
      Row() {
        Text(this.title)
          .fontSize(13)
          .fontColor(COL_TEXT)
          .layoutWeight(1)
        Button('+ 添加')
          .fontSize(12)
          .backgroundColor(COL_HOVER)
          .fontColor(COL_TEXT)
          .onClick(() => {
            const next: string[] = this.rows.slice()
            next.push('')
            this.onChange(next)
          })
      }
      .width('100%')

      ForEach(this.rows, (item: string, index: number) => {
        Row({ space: 8 }) {
          TextInput({ text: item, placeholder: this.placeholder })
            .fontSize(12)
            .fontColor(COL_TEXT)
            .backgroundColor('#FF10141B')
            .layoutWeight(1)
            .onChange((v: string) => {
              const next: string[] = this.rows.slice()
              next[index] = v
              this.onChange(next)
            })
          Button('−')
            .fontSize(12)
            .width(36)
            .backgroundColor(COL_HOVER)
            .fontColor(COL_ERR)
            .onClick(() => {
              const next: string[] = this.rows.slice()
              next.splice(index, 1)
              this.onChange(next)
            })
        }
        .width('100%')
      }, (item: string, index: number) => index.toString())
    }
    .width('100%')
    .alignItems(HorizontalAlign.Start)
    .padding({ top: 8, bottom: 8 })
  }
}

/** 页头 */
@Component
export struct PageHeader {
  @Prop title: string = ''
  @Prop subtitle: string = ''

  build() {
    Column({ space: 4 }) {
      Text(this.title)
        .fontSize(20)
        .fontWeight(FontWeight.Bold)
        .fontColor(COL_TEXT)
      if (this.subtitle.length > 0) {
        Text(this.subtitle)
          .fontSize(12)
          .fontColor(COL_MUTE)
      }
    }
    .width('100%')
    .alignItems(HorizontalAlign.Start)
    .margin({ bottom: 16 })
  }
}
