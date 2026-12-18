#!/bin/sh
# 一键启动：核心代理（含桥接层）+ 本地控制台
# 用法：sh start-all.sh   停止：sh stop-all.sh
cd "$(dirname "$0")" || exit 1

DATA=".data"
mkdir -p "$DATA"
CORE_PID_FILE="$DATA/core.pid"
GUI_PID_FILE="$DATA/gui.pid"

# 停止旧实例（stop-all.sh 同时覆盖 pid 文件缺失、手动启动残留的情况）
sh stop-all.sh >/dev/null 2>&1
sleep 1

# 启动核心（内含桥接层 31183）
sh ./start.sh > "$DATA/core.out" 2>&1 &
echo $! > "$CORE_PID_FILE"

# 等待核心就绪
i=0
while [ $i -lt 40 ]; do
  if curl -s -o /dev/null --max-time 2 http://127.0.0.1:31183/api/status 2>/dev/null; then
    break
  fi
  sleep 1
  i=$((i + 1))
done

# 启动控制台（31182）
node gui/server.js > "$DATA/gui.out" 2>&1 &
echo $! > "$GUI_PID_FILE"

sleep 2
echo "------------------------------------------------------------"
echo "核心代理:  http://127.0.0.1:31181"
echo "核心桥接:  http://127.0.0.1:31183  (仅内部使用)"
echo "控制台:    http://127.0.0.1:31182"
echo "核心 PID:  $(cat "$CORE_PID_FILE")"
echo "控制台 PID: $(cat "$GUI_PID_FILE")"
echo "------------------------------------------------------------"
echo "停止：sh stop-all.sh"
