#!/bin/sh
# 打包鸿蒙 PC HAP（需 DevEco Studio / hvigor 环境）
# 用法：sh build-hap.sh
cd "$(dirname "$0")/hap" || exit 1

if command -v hvigorw >/dev/null 2>&1; then
  RUN="hvigorw"
elif [ -f ./hvigorw ]; then
  RUN="sh ./hvigorw"
else
  echo "未找到 hvigorw：请用 DevEco Studio 打开 ohos/hap 构建，或把 hvigorw 加入 PATH" >&2
  exit 1
fi

$RUN assembleHap --mode module -p module=entry@default -p product=default --no-daemon
echo "产物：ohos/hap/entry/build/default/outputs/default/entry-default-unsigned.hap"
