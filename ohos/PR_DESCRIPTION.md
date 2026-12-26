### Ⅰ. 描述此PR的作用：

新增鸿蒙（HarmonyOS）PC 移植层 `ohos/`，以 Node.js 核心 + ArkTS/ArkUI 原生 HAP 前端的方式运行 dev-sidecar，无需 Electron 桌面端，也不通过浏览器端口打开界面。

上游 `packages/` 与 `vendor/ds-core` **零改动**，全部新增代码集中在 `ohos/` 目录。

移植层包含四部分：

| 文件 | 作用 |
| --- | --- |
| `ohos/runner.js` | Node 运行器，加载上游 `packages/core` 的 api，复用原生 `sni` / `proxy` / `preSetIpList` / `dns.mapping` 与配置合并语义 |
| `ohos/core-bridge.js` | 桥接层，把上游 api 暴露给 HAP 前端（状态 / 配置 / 模式 / 插件 / 流量 / 证书 / 测速 / 启停），并做代理子进程守护 |
| `ohos/hap/` | ArkTS / ArkUI 原生 HAP 前端，覆盖上游 13 个 server tab、插件页、证书安装引导、代理开关与退出确认，不通过浏览器打开 |
| `ohos/start.sh` `start-all.sh` `stop-all.sh` `ensure-links.sh` | 幂等启停、软链自修复、残留进程清理 |

平台差异的处理：

- **系统代理**：鸿蒙上不调用上游 `sysproxy`（该包无 arm64/ohos 二进制），改为引导用户在系统网络设置里手动指定 `127.0.0.1:31181`
- **CA bundle**：不调用上游原生装包能力，改为在控制台给出证书安装引导（下载 / 复制路径 / 重检信任状态）
- **增强模式（overwall）**：移植层始终不主动开启，只在用户显式选择时按上游语义生效
- **可写目录**：CA 私钥、日志、配置统一落在 `ohos/.data/`（已在 `.gitignore` 中排除，私钥不入库）

`ohos/intercept-null-fix.js` 处理了一处上游的空值崩溃：上游用 `null` 表示「删除某条规则」，`intercepts` 的清洗只发生在 `util.match.js` 的 `matchHostname` 一路，`buildIntercepts` 漏了，遇到 `intercepts[host][path] === null` 时下游读 `null.script` 会抛异常。本 PR 在配置进入核心之前，用上游自己的 `deleteNullItems` 做同样语义的清洗，**不修改上游文件**。

### Ⅱ. 此PR修复了哪个issue吗？

无对应 issue。

### Ⅲ. 界面变化截屏

前端为 ArkTS / ArkUI 原生 HAP 应用（`ohos/hap/`，设备类型 `2in1`），不再通过浏览器端口打开；界面结构对齐上游 Electron 版：首页、13 个加速服务配置页、插件页、证书安装引导抽屉。

<!-- 待补充：首页、拦截设置、DNS 设置、证书安装抽屉的界面截屏 -->
