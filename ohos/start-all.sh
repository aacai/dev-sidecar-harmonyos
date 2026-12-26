#!/bin/sh
# 一键启动：核心代理（含桥接层 31183），供鸿蒙 HAP 前端连接
# 用法：sh start-all.sh   停止：sh stop-all.sh
# 前端为原生 HAP 应用（ohos/hap/），不再提供 31182 浏览器控制台。
cd "$(dirname "$0")" || exit 1

DATA=".data"
mkdir -p "$DATA"
CORE_PID_FILE="$DATA/core.pid"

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

echo "------------------------------------------------------------"
echo "核心代理:  http://127.0.0.1:31181"
echo "核心桥接:  http://127.0.0.1:31183  (供 HAP 前端使用)"
echo "核心 PID:  $(cat "$CORE_PID_FILE")"
echo "前端:      打开 DevSidecar HAP 应用（ohos/hap/）"
echo "停止：sh stop-all.sh"
echo "------------------------------------------------------------"
