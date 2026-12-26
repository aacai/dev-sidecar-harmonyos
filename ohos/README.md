# 鸿蒙 PC 移植层（ohos/）

本目录是在 **OpenHarmony PC** 上运行 dev-sidecar 的适配层与 **原生 HAP 前端**。

上游 Electron 界面依赖 `hvigor / ohpm / hdc / AGC` 签名工具链，鸿蒙设备上无法构建，
因此这里用 **ArkTS / ArkUI 原生 HAP**（`ohos/hap/`）替代 GUI，界面不经过浏览器、不监听前端网页端口，
业务逻辑完全复用上游 `packages/core`。

---

## 架构

```
┌──────────────────────────────────────────────┐
│  DevSidecar HAP（ArkTS / ArkUI 原生窗口）     │
│  ohos/hap/  →  通过 @ohos.net.http 访问桥接   │
└──────────────────────┬───────────────────────┘
                       │ 127.0.0.1:31183 (JSON)
┌──────────────────────▼───────────────────────┐
│  Node 核心 runner.js + core-bridge.js        │
│  加载 packages/core，拉起 mitmproxy 子进程    │
└──────────────────────────────────────────────┘
```

| 服务 | 地址 | 说明 |
|---|---|---|
| 代理 | `http://127.0.0.1:31181` | 给浏览器 / 终端 / 微信等任意客户端用 |
| 核心桥接 | `http://127.0.0.1:31183` | 供 HAP 前端读写核心状态与配置（不再有 31182 浏览器控制台） |

## 快速开始

### 1. 在鸿蒙 PC 上启动核心代理

```sh
cd ohos
sh start-all.sh      # 启动核心代理 + 桥接层
sh stop-all.sh       # 停止全部（幂等，可反复执行）
```

### 2. 构建并安装 HAP 应用

已用 **HarmonyOS command-line-tools 26.0.1.450**（SDK API 26 / hvigor 6.26.22）实测构建通过：
`entry-default-unsigned.hap` 约 673 KB。工程 `compatibleSdkVersion` 为 `5.0.0(12)`（兼容 API 12 起），
设备类型 `2in1`。

前置条件：用户主目录需配置 `.npmrc`（`@ohos` 包在华为仓库，不在 npmjs）：

```ini
registry=https://repo.huaweicloud.com/repository/npm/
@ohos:registry=https://repo.harmonyos.com/npm/
```

构建命令（Windows PowerShell 示例，把 `D:\env\commandline-tools-windows-x64-26.0.1.450\command-line-tools\bin` 加入 PATH 后）：

```powershell
cd ohos\hap
hvigorw.bat assembleHap --mode module -p module=entry@default -p product=default --no-daemon
# 产物：ohos\hap\entry\build\default\outputs\default\entry-default-unsigned.hap
```

或用 **VSCode 任务**（`.vscode/tasks.json`，`Ctrl+Shift+B` 默认触发 `OHOS: 构建 HAP`）：
`ohos/build-hap.js` 会自动发现 `hvigorw` / `hdc`（PATH、环境变量或常见安装目录）并按需补齐 `.npmrc`，
不写死本机路径；另有「构建并安装 HAP」「清理 HAP 构建产物」「接口契约测试」三个任务。
等价命令为 `sh build-hap.sh [--install] [--clean] [--release]` 或 `node ohos/build-hap.js`；
DevEco Studio 打开 `ohos/hap/` 亦可签名构建（真机安装需签名包）。

打开桌面上的 **DevSidecar** 应用即可操作，无需浏览器。

## 目录职责

| 文件 | 职责 |
|---|---|
| `runner.js` | 拉起上游 `packages/core`，加载配置、按模式应用策略、启动 mitmproxy 子进程 |
| `core-bridge.js` | 核心桥接层，向上游 api 暴露状态/配置/模式/插件/流量/证书/测速/启停等 HTTP 接口，并守护代理子进程 |
| `mitmproxy-entry.js` | 代理子进程入口（对应上游 GUI 的 `src/bridge/mitmproxy.js`） |
| `hap/` | **ArkTS / ArkUI 原生 HAP 工程**：首页、13 个加速服务标签页、服务分组、系统代理、日志与流量、GitHub 状态、设置、帮助中心、插件页、根证书安装引导 |
| `ensure-links.sh` | 自愈：重建 `node_modules/@blue-frontier/*` 软链（npm install 会清掉它们） |
| `clean-user-config.js` | 自愈：清理用户配置里被 `null` 污染的远程规则（`--check` 只检查不修改） |
| `start-all.sh` / `start.sh` / `stop-all.sh` | 幂等启停、软链自修复、停止代理与退出全部服务 |
| `build-hap.sh` / `install-hap.sh` | HAP 打包与 hdc 安装辅助脚本 |
| `test/contract-test.js` | 校验 HAP 前端调用的接口与 core-bridge 路由一一对应，`node test/contract-test.js` |

## 根证书

MITM 代理需要客户端信任本机根证书，证书在：

```
ohos/.data/.dev-sidecar/dev-sidecar.ca.crt
```

鸿蒙的系统 CA 目录由 root 持有，程序**无法自动安装**，需手动导入一次：
HAP「系统代理」页 →「安装根证书（查看步骤）」→「导出根证书」，按抽屉里的步骤操作，再点「重新检测」。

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
- 托盘图标等原生能力依赖 Electron，在鸿蒙上不再提供。
- 网页诊断依赖 Chromium DevTools 协议（Electron 壳层能力），HAP 中给出替代定位手段。
- `app.mode` 沿用上游三态：`safe` / `default` / `ow`。
