#!/bin/sh
# 自愈：确保 node_modules/@blue-frontier 下的两个软链存在。
# 这两个包不在 package.json 里（它们指向本仓库的 packages/core 与 packages/mitmproxy），
# 任何 npm install 都可能把它们清掉，导致代理子进程 MODULE_NOT_FOUND 启动失败。
cd "$(dirname "$0")" || exit 1

BASE="$(cd .. && pwd)/packages"
DIR="node_modules/@blue-frontier"

mkdir -p "$DIR" || exit 1

python3 - "$DIR" "$BASE" <<'PYEOF'
import os, sys
d, base = sys.argv[1], sys.argv[2]
for name, target in (('dev-sidecar', base + '/core'), ('mitmproxy', base + '/mitmproxy')):
    p = os.path.join(d, name)
    if os.path.islink(p) and os.path.realpath(p) == os.path.realpath(target):
        continue
    if os.path.islink(p):
        os.unlink(p)
    elif os.path.exists(p):
        # 是真实目录而非软链：不覆盖，只提示
        print('warn: %s is a real directory, skip relink' % p)
        continue
    os.symlink(target, p)
    print('linked %s -> %s' % (name, target))
PYEOF
