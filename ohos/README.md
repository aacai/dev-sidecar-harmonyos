# 鸿蒙 PC 移植层（ohos/）

本目录是在 **OpenHarmony PC** 上运行 dev-sidecar 的适配层与本地控制台。

上游 Electron 界面依赖 `hvigor / ohpm / hdc / AGC` 签名工具链，鸿蒙设备上无法构建，
因此这里用**纯 Node.js 的本地 Web 控制台**替代 GUI，业务逻辑完全复用上游 `packages/core`。

---

## 快速开始

```sh
cd ohos
sh start-all.sh      # 启动核心代理 + 控制台
sh stop-all.sh       # 停止全部（幂等，可反复执行）
```

| 服务 | 地址 | 说明 |
|---|---|---|
| 代理 | `http://127.0.0.1:31181` | 给浏览器 / 终端 / 微信等任意客户端用 |
| 控制台 | `http://127.0.0.1:31182` | 图形界面，浏览器打开即可 |
| 核心桥接 | `http://127.0.0.1:31183` | 内部接口，控制台通过它读写核心状态 |

## 目录职责

| 文件 | 职责 |
|---|---|
| `runner.js` | 拉起上游 `packages/core`，加载配置、按模式应用策略、启动 mitmproxy 子进程 |
| `core-bridge.js` | 在核心进程内开 HTTP 接口，供控制台读取/修改配置与状态 |
| `mitmproxy-entry.js` | 代理子进程入口（对应上游 GUI 的 `src/bridge/mitmproxy.js`） |
| `gui/server.js` | 控制台服务端，含根证书信任检测 |
| `gui/index.html` | 控制台前端（单文件），13 个 server 标签页 + 插件页 |
| `ensure-links.sh` | 自愈：重建 `node_modules/@blue-frontier/*` 软链（npm install 会清掉它们） |
| `clean-user-config.js` | 自愈：清理用户配置里被 `null` 污染的远程规则（`--check` 只检查不修改） |
| `test/` | jsdom 交互测试，`node test/ui-test.js` |

## 根证书

MITM 代理需要客户端信任本机根证书，证书在：

```
ohos/.data/.dev-sidecar/dev-sidecar.ca.crt
```

鸿蒙的系统 CA 目录由 root 持有，程序**无法自动安装**，需手动导入一次：
控制台「代理」页 → 「安装根证书（查看步骤）」，按抽屉里的步骤操作，再点「重新检测」。

## 与上游的差异

**上游 `packages/` 目录零改动**，行为与上游完全一致。

唯一的业务层改动在子模块 `vendor/ds-core`（分支 `fix/null-intercept-crash`）：

```js
// vendor/ds-core/mitmproxy/src/options.js
// buildIntercepts() 开头
mergeApi.deleteNullItems(intercepts)
```

原因：远程配置用 `null` 表示「删除该规则」，`buildIntercepts` 未剔除这些 null 项，
下游遍历时会抛 `Cannot read properties of null (reading 'script')`。
这里复用上游自己 `matchHostname` 已在用的 `mergeApi.deleteNullItems`，不引入新语义。

## 已知限制

- 无法自动设置系统代理（需在系统设置里手动填 `127.0.0.1:31181`）。
- 无法自动安装根证书（见上）。
- 托盘图标等原生能力依赖 Electron，在鸿蒙上以网页替代。
- `app.mode` 沿用上游三态：`safe` / `default` / `ow`。
