#!/bin/sh
# 打包鸿蒙 PC HAP（自动发现 hvigorw / hdc，跨 Windows / Linux / macOS）
# 用法：sh build-hap.sh [--install] [--clean] [--release]
cd "$(dirname "$0")" || exit 1
exec node build-hap.js "$@"
