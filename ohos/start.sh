#!/bin/sh
# 在鸿蒙 PC 上启动 DevSidecar 核心代理（无 Electron GUI、无系统代理自动开关）
cd "$(dirname "$0")" || exit 1

PIDFILE=".data/dev-sidecar.pid"

# 0) 自愈软链：node_modules/@blue-frontier 下的两个软链指向本仓库的 packages/core 与
#    packages/mitmproxy，不在 package.json 里，任何 npm install 都可能清掉它们，
#    导致代理子进程 MODULE_NOT_FOUND 启动失败。这里每次启动前检查并重建。
sh ensure-links.sh >/dev/null 2>&1

# 0.5) 自愈用户配置：清掉被 null 污染的远程规则。
#      上游用 doDiff 把「用户配置 vs 默认+远程配置」的差异存进 config.json，
#      值为 null 表示「删除该规则」。若某个路径在远程配置里本来有值、这里却是 null，
#      说明它是被误写进去的 —— 合并后会把远程规则整条抹掉，GitHub 等站点直接不通。
#      详见 clean-user-config.js 顶部的说明。
node clean-user-config.js 2>&1 | grep -v '^\[INFO\]'

# 1) 停掉上一轮记录的主进程
if [ -f "$PIDFILE" ]; then
  OLD_PID=$(cat "$PIDFILE" 2>/dev/null)
  if [ -n "$OLD_PID" ] && kill -0 "$OLD_PID" 2>/dev/null; then
    echo "停止旧实例 PID=$OLD_PID"
    kill -9 "$OLD_PID" 2>/dev/null
  fi
  python3 -c "import os,sys; os.path.exists(sys.argv[1]) and os.remove(sys.argv[1])" "$PIDFILE"
fi

# 2) 清理孤儿子进程（mitmproxy 子进程）。只杀本项目路径下的，避免误伤其它 node 进程。
#    旧实例被 SIGKILL 时子进程会变成孤儿并继续占用 31181 端口，
#    导致新实例 listen EADDRINUSE —— 这是之前"卡住"的根因。
for p in $(ps -ef 2>/dev/null | grep 'dev-sidecar/ohos/mitmproxy-entry.js' | grep -v grep | awk '{print $2}'); do
  echo "清理孤立 mitmproxy 子进程 PID=$p"
  kill -9 "$p" 2>/dev/null
done

# 3) 等端口释放
sleep 1

exec node runner.js
