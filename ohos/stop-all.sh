#!/bin/sh
# 停止核心代理、代理子进程与控制台。
# 幂等：反复执行无副作用；手动启动（没有 pid 文件）时也能靠进程扫描清干净。
cd "$(dirname "$0")" || exit 1
ROOT=$(pwd -P)
DATA="$ROOT/.data"

# 1) 先按 PID 文件清理
for f in "$DATA/core.pid" "$DATA/gui.pid" "$DATA/dev-sidecar.pid"; do
  [ -f "$f" ] || continue
  P=$(cat "$f" 2>/dev/null)
  [ -n "$P" ] && kill -9 "$P" 2>/dev/null
  python3 -c "import os,sys; os.path.exists(sys.argv[1]) and os.remove(sys.argv[1])" "$f"
done

# 2) 再扫本项目进程（只杀工作目录或命令行属于本项目的 node 进程，不误伤其它 node）
for p in $(ps -ef 2>/dev/null | grep -E 'node (runner\.js|.*mitmproxy-entry\.js|.*gui/server\.js)' | grep -v grep | awk '{print $2}'); do
  [ "$p" = "$$" ] && continue
  CWD=$(readlink "/proc/$p/cwd" 2>/dev/null)
  CMD=$(tr '\0' ' ' < "/proc/$p/cmdline" 2>/dev/null)
  case "$CWD|$CMD" in
    "$ROOT"*|*"$ROOT"*) kill -9 "$p" 2>/dev/null ;;
  esac
done

echo "已停止核心代理与控制台"
