#!/bin/sh
# 启动 DevSidecar 代理核心 + Web 控制台（鸿蒙 PC）
# 控制台地址：http://127.0.0.1:31182
cd "$(dirname "$0")/.." || exit 1

# 代理核心不存在则先拉起（start.sh 自带防重，端口占用会自动清旧实例）
if ! curl -s -o /dev/null http://127.0.0.1:31181 2>/dev/null; then
  echo "启动代理核心…"
  sh ./start.sh >/dev/null 2>&1 &
fi

# 控制台防重
PIDFILE=".data/gui.pid"
if [ -f "$PIDFILE" ]; then
  OLD=$(cat "$PIDFILE" 2>/dev/null)
  if [ -n "$OLD" ] && kill -0 "$OLD" 2>/dev/null; then
    kill -9 "$OLD" 2>/dev/null
  fi
  rm -f "$PIDFILE"
fi

echo "启动 Web 控制台 http://127.0.0.1:31182"
echo $$ > "$PIDFILE"
exec node gui/server.js
