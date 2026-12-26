#!/bin/sh
# 通过 hdc 把 HAP 安装到鸿蒙 PC 设备
# 用法：sh install-hap.sh [hap文件路径]
ROOT=$(cd "$(dirname "$0")" && pwd)
HAP="${1:-$ROOT/hap/entry/build/default/outputs/default/entry-default-unsigned.hap}"
if [ ! -f "$HAP" ]; then
  echo "找不到 HAP：$HAP（先执行 sh build-hap.sh 或在 DevEco Studio 中构建签名包）" >&2
  exit 1
fi
exec hdc install -r "$HAP"
