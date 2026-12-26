import { COL_CARD, COL_ERR, COL_HOVER, COL_LINE, COL_MUTE, COL_TEXT } from './UI'

export interface RowSpec {
  key: string
  value: string
  enabled: boolean
  family: string
}

export function emptyRow(): RowSpec {
  return { key: '', value: '', enabled: true, family: '4' }
}

/** 结构化行编辑器：TLS / 白名单 / DNS 映射 / 域名列表，对齐上游 server.vue 的行编辑器 */
@Component
export struct RowEditor {
  @Prop title: string = ''
  @Prop mode: string = 'domains' // tls | whitelist | dns | domains
  @Prop rows: RowSpec[] = []
  @Prop providers: string[] = []
  onChange: (rows: RowSpec[]) => void = () => {}

  private optionsFor(row: RowSpec): SelectOption[] {
    let vals: string[] = []
    if (this.mode === 'tls') {
      vals = ['TLSv1.3', 'TLSv1.2']
    } else if (this.mode === 'whitelist') {
      vals = ['true', 'false']
    } else if (this.mode === 'dns') {
      vals = this.providers.length > 0 ? this.providers : ['local']
    }
    const out: SelectOption[] = []
    for (const v of vals) {
      const opt: SelectOption = { value: v }
      out.push(opt)
    }
    return out
  }

  private familyOptions(): SelectOption[] {
    const v4: SelectOption = { value: '4' }
    const v6: SelectOption = { value: '6' }
    return [v4, v6]
  }

  private selectedFor(row: RowSpec): number {
    const opts: SelectOption[] = this.optionsFor(row)
    let cur: string = row.value
    if (this.mode === 'whitelist') {
      cur = row.value === 'true' ? 'true' : 'false'
    } else if (this.mode === 'tls') {
      cur = row.value === 'TLSv1.2' ? 'TLSv1.2' : 'TLSv1.3'
    }
    for (let i: number = 0; i < opts.length; i++) {
      if (opts[i].value === cur) {
        return i
      }
    }
    return 0
  }

  private updateRow(index: number, patch: RowSpec): void {
    const next: RowSpec[] = this.rows.slice()
    const cur: RowSpec = next[index]
    next[index] = {
      key: patch.key !== undefined ? patch.key : cur.key,
      value: patch.value !== undefined ? patch.value : cur.value,
      enabled: patch.enabled !== undefined ? patch.enabled : cur.enabled,
      family: patch.family !== undefined ? patch.family : cur.family
    }
    this.onChange(next)
  }

  build() {
    Column({ space: 8 }) {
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
            const next: RowSpec[] = this.rows.slice()
            next.push(emptyRow())
            this.onChange(next)
          })
      }
      .width('100%')

      if (this.rows.length === 0) {
        Text('暂无配置项，点「+ 添加」新增。')
          .fontSize(12)
          .fontColor(COL_MUTE)
      }

      ForEach(this.rows, (row: RowSpec, index: number) => {
        Row({ space: 8 }) {
          TextInput({ text: row.key, placeholder: '域名' })
            .fontSize(12)
            .fontColor(COL_TEXT)
            .backgroundColor('#FF10141B')
            .layoutWeight(1)
            .onChange((v: string) => {
              this.updateRow(index, { key: v, value: row.value, enabled: row.enabled, family: row.family })
            })

          if (this.mode === 'tls' || this.mode === 'whitelist' || this.mode === 'dns') {
            Select(this.optionsFor(row))
              .selected(this.selectedFor(row))
              .font({ size: 12 })
              .backgroundColor('#FF10141B')
              .width(150)
              .onSelect((idx: number, val?: string) => {
                this.updateRow(index, { key: row.key, value: val || '', enabled: row.enabled, family: row.family })
              })
          }

          if (this.mode === 'dns') {
            Select(this.familyOptions())
              .selected(row.family === '6' ? 1 : 0)
              .font({ size: 12 })
              .backgroundColor('#FF10141B')
              .width(90)
              .onSelect((idx: number, val?: string) => {
                this.updateRow(index, { key: row.key, value: row.value, enabled: row.enabled, family: val || '4' })
              })
          }

          if (this.mode === 'tls') {
            Toggle({ type: ToggleType.Switch, isOn: row.enabled })
              .onChange((isOn: boolean) => {
                this.updateRow(index, { key: row.key, value: row.value, enabled: isOn, family: row.family })
              })
          }

          Button('−')
            .fontSize(12)
            .width(36)
            .backgroundColor(COL_HOVER)
            .fontColor(COL_ERR)
            .onClick(() => {
              const next: RowSpec[] = this.rows.slice()
              next.splice(index, 1)
              this.onChange(next)
            })
        }
        .width('100%')
      }, (row: RowSpec, index: number) => index.toString())
    }
    .width('100%')
    .alignItems(HorizontalAlign.Start)
    .padding({ top: 8, bottom: 8 })
    .border({ width: { bottom: 1 }, color: COL_LINE })
  }
}
