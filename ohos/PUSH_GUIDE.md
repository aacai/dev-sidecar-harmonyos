# 推送说明

## 当前状态

- 分支：`feat/ohos-harmonyos-pc`（基于上游 `master`，领先 4 个提交）
- 远程 `origin`：`https://github.com/aacai/dev-sidecar-harmonyos.git`（你的 fork）
- 上游 `upstream`：`https://github.com/docmirror/dev-sidecar.git`
- 镜像 `mirror`：`https://v4.gh-proxy.org/https://github.com/docmirror/dev-sidecar.git`（只读，仅 fetch 用）

## 推送前必须先启动本地代理

本机直连 `github.com:443` 不通（TCP 层被拦），**git push 必须走我们自己的代理**。
仓库级代理已配好（只影响本仓库，不污染全局）：

```sh
git config --local http.proxy http://127.0.0.1:31181
git config --local http.sslCAInfo "$PWD/ohos/.data/.dev-sidecar/dev-sidecar.ca.crt"
```

启动代理核心（只监听本地端口，**不会改系统代理设置**）：

```sh
sh ohos/start.sh
```

验证链路通不通：

```sh
curl -s -o /dev/null -w "%{http_code}\n" \
  --proxy http://127.0.0.1:31181 \
  --cacert ohos/.data/.dev-sidecar/dev-sidecar.ca.crt \
  https://github.com/
# 期望输出 200
```

## 推送

```sh
cd /storage/Users/currentUser/Documents/Projects/dev-sidecar
git push -u origin feat/ohos-harmonyos-pc
```

认证方式二选一：

- **PAT**：GitHub → Settings → Developer settings → Personal access tokens → 勾 `repo` 权限 → 生成后复制。
  推送时用户名填 `aacai`，密码处粘贴 token。
- **SSH key**：`ssh-keygen -t ed25519 -C "achen2002@qq.com"`，把公钥加到 GitHub 账号，
  然后 `git remote set-url origin git@github.com:aacai/dev-sidecar-harmonyos.git`。

> 注意：GitHub 已禁用「账号密码 + API」认证，密码只能用于 git push 这类 git 操作，
> API 调用（如建 PR）必须用 PAT。

## 开 PR

推送后去这个地址开 PR，目标选上游仓库的 `master` 分支：

```
https://github.com/aacai/dev-sidecar-harmonyos/compare/master...feat/ohos-harmonyos-pc?expand=1
```

PR 描述已按上游模板（`.github/PULL_REQUEST_TEMPLATE.md` 三段式）写好，
内容在 `ohos/PR_DESCRIPTION.md`，直接复制粘贴即可。
模板第三段要求界面截屏 —— 需补图。

## 推送完成后

上游 fork 的 `master` 仍停在原处，不影响。后续若上游有更新：

```sh
git fetch upstream master
git rebase upstream/master
git push --force-with-lease origin feat/ohos-harmonyos-pc
```
