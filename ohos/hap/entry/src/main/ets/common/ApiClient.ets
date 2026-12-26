import { util } from '@kit.ArkTS'
import { http } from '@kit.NetworkKit'
import { promptAction } from '@kit.ArkUI'
import { pasteboard } from '@kit.BasicServicesKit'

export const BRIDGE_BASE: string = 'http://127.0.0.1:31183'
export const PROXY_DEFAULT: string = 'http://127.0.0.1:31181'

export interface LocalStatus {
  alive: boolean
  pid: number
  proxy: string
  port: number
  cert: boolean
  certPath: string
  started: string
  now: string
}

export interface CaTrust {
  certPath: string
  exists: boolean
  trusted: boolean | null
  proxyOk: boolean | null
  detail: string
}

export interface TestResult {
  url: string
  ok: boolean
  code: number
  time: number
  size: number
  error: string
}

export interface SpeedEntry {
  hostname: string
  port: number
  alive: string[]
  backupList: Object[]
}

export interface TrafficStats {
  total: Record<string, Object>
  processStats: Object[]
  domainStats: Object[]
}

export interface StatusResponse {
  local: Record<string, Object>
  status: Record<string, Object>
  config: Record<string, Object>
  userConfig: Record<string, Object>
  traffic: TrafficStats | null
  speed: Record<string, Object>
}

/** 将任意 JSON 解析结果安全地转成可索引对象 */
export function asObj(v: Object): Record<string, Object> {
  if (v === null || v === undefined || typeof v !== 'object') {
    return {} as Record<string, Object>
  }
  return v as Record<string, Object>
}

export function asArr(v: Object): Object[] {
  if (Array.isArray(v)) {
    return v as Object[]
  }
  return []
}

export function asStr(v: Object, dflt: string = ''): string {
  if (v === null || v === undefined) {
    return dflt
  }
  return String(v)
}

export function asBool(v: Object, dflt: boolean = false): boolean {
  if (v === null || v === undefined) {
    return dflt
  }
  return v === true || v === 'true'
}

export function asNum(v: Object, dflt: number = 0): number {
  const n: number = Number(v)
  return Number.isFinite(n) ? n : dflt
}

/** 按点分路径读配置，如 getPath(cfg, 'server.dns.speedTest.enabled') */
export function getPath(obj: Object, keyPath: string, dflt?: Object): Object {
  let cur: Object = obj
  const parts: string[] = keyPath.split('.')
  for (const part of parts) {
    if (cur === null || cur === undefined || typeof cur !== 'object') {
      return dflt as Object
    }
    cur = asObj(cur)[part]
  }
  return cur === undefined || cur === null ? (dflt as Object) : cur
}

/** 按点分路径写配置（就地修改） */
export function setPath(obj: Record<string, Object>, keyPath: string, value: Object): void {
  const parts: string[] = keyPath.split('.')
  let cur: Record<string, Object> = obj
  for (let i: number = 0; i < parts.length - 1; i++) {
    const next: Object = cur[parts[i]]
    if (next === null || next === undefined || typeof next !== 'object') {
      cur[parts[i]] = {} as Record<string, Object>
    }
    cur = asObj(cur[parts[i]])
  }
  cur[parts[parts.length - 1]] = value
}

export function cloneObj<T>(v: T): T {
  return JSON.parse(JSON.stringify(v)) as T
}

export function bytes(n: Object): string {
  const num: number = asNum(n, 0)
  if (num < 1024) {
    return `${num} B`
  }
  if (num < 1048576) {
    return `${(num / 1024).toFixed(1)} KB`
  }
  if (num < 1073741824) {
    return `${(num / 1048576).toFixed(1)} MB`
  }
  return `${(num / 1073741824).toFixed(2)} GB`
}

export function parseJsonOrNull(text: string): Object | null {
  const trimmed: string = text.trim()
  if (!trimmed) {
    return {} as Record<string, Object>
  }
  try {
    return JSON.parse(trimmed) as Object
  } catch (e) {
    return null
  }
}

/** 域名行 → 字符串数组（对齐上游 server.vue 的 toDomains） */
export function toDomains(rows: string[]): string[] {
  const out: string[] = []
  for (const raw of rows) {
    const k: string = raw.replace(/\s+/g, '')
    if (!k) {
      continue
    }
    if (/^[\d]+$/.test(k)) {
      continue
    }
    if (!out.includes(k)) {
      out.push(k)
    }
  }
  return out
}

/** 配置中的域名列表（数组或对象）→ 行列表 */
export function toDomainRows(domains: Object): string[] {
  const rows: string[] = []
  if (Array.isArray(domains)) {
    for (const d of (domains as Object[])) {
      if (typeof d === 'string' && d) {
        rows.push(d)
      }
    }
  } else if (domains !== null && domains !== undefined && typeof domains === 'object') {
    const map: Record<string, Object> = asObj(domains)
    for (const k of Object.keys(map)) {
      if (map[k] !== false && map[k] !== null && map[k] !== undefined) {
        rows.push(k)
      }
    }
  }
  return rows
}

export function toast(message: string, kind: string = ''): void {
  promptAction.showToast({ message: message, duration: 3200 })
}

export async function copyText(text: string): Promise<boolean> {
  try {
    const data: pasteboard.PasteData = pasteboard.createPlainTextData(text)
    await pasteboard.getSystemPasteboard().setData(data)
    return true
  } catch (e) {
    return false
  }
}

export interface RawResponse {
  ok: boolean
  status: number
  body: Record<string, Object>
  raw: string
}

export interface ModeBody { mode: string }
export interface ActionBody { action: string }
export interface PatchBody { path: string; value: Object; restart: boolean }
export interface PluginBody { key: string; enabled: boolean }
export interface TestBody { urls: string[] }

export class ApiClient {
  static async request(method: string, path: string, body?: Object): Promise<RawResponse> {
    const req: http.HttpRequest = http.createHttp()
    const options: http.HttpRequestOptions = {
      method: method === 'POST' ? http.RequestMethod.POST : http.RequestMethod.GET,
      header: { 'Content-Type': 'application/json' },
      connectTimeout: 10000,
      readTimeout: 60000,
      extraData: body === undefined ? undefined : JSON.stringify(body)
    }
    try {
      const resp: http.HttpResponse = await req.request(BRIDGE_BASE + path, options)
      const text: string = typeof resp.result === 'string' ? resp.result : JSON.stringify(resp.result)
      let parsed: Record<string, Object> = {} as Record<string, Object>
      try {
        parsed = asObj(JSON.parse(text))
      } catch (e) {
        parsed = {} as Record<string, Object>
      }
      const ok: boolean = resp.responseCode >= 200 && resp.responseCode < 300
      return { ok: ok, status: resp.responseCode, body: parsed, raw: text }
    } finally {
      req.destroy()
    }
  }

  static async get(path: string): Promise<Record<string, Object>> {
    const r: RawResponse = await ApiClient.request('GET', path)
    if (!r.ok) {
      throw new Error(asStr(r.body.error, `HTTP ${r.status}`))
    }
    return r.body
  }

  static async post(path: string, body?: Object): Promise<Record<string, Object>> {
    const payload: Object = body === undefined ? new Object() : body
    const r: RawResponse = await ApiClient.request('POST', path, payload)
    if (!r.ok) {
      throw new Error(asStr(r.body.error, `HTTP ${r.status}`))
    }
    return r.body
  }

  static async patch(path: string, value: Object, restart: boolean = true): Promise<void> {
    const body: PatchBody = { path: path, value: value, restart: restart }
    await ApiClient.post('/api/config/patch', body)
  }

  /** 读取根证书原始 PEM 内容，供 HAP 保存到沙箱 */
  static async fetchCert(): Promise<ArrayBuffer> {
    const req: http.HttpRequest = http.createHttp()
    try {
      const resp: http.HttpResponse = await req.request(BRIDGE_BASE + '/api/cert', {
        method: http.RequestMethod.GET,
        connectTimeout: 10000,
        readTimeout: 15000
      })
      if (resp.responseCode < 200 || resp.responseCode >= 300) {
        throw new Error(`HTTP ${resp.responseCode}`)
      }
      if (resp.result instanceof ArrayBuffer) {
        return resp.result
      }
      const encoder: util.TextEncoder = new util.TextEncoder()
      return encoder.encodeInto(asStr(resp.result)).buffer as ArrayBuffer
    } finally {
      req.destroy()
    }
  }
}
