#!/bin/bash
# SPDX-License-Identifier: MIT
# Copyright (C) 2026 VIKINGYFY

set -euo pipefail

# 让宿主机的 Go 直接充当 feed 里 Go 的 bootstrap，省掉一次耗时编译。
# R7800/ACRH17 上跑的插件（如 sing-box、homeproxy 类）都会用到 Go 工具链。
GO_ROOT=$(go env GOROOT)
test -x "$GO_ROOT/bin/go"

sed -i '/^CONFIG_GOLANG_BUILD_BOOTSTRAP=/d; /^# CONFIG_GOLANG_BUILD_BOOTSTRAP is not set$/d; /^CONFIG_GOLANG_EXTERNAL_BOOTSTRAP_ROOT=/d' .config
printf '# CONFIG_GOLANG_BUILD_BOOTSTRAP is not set\nCONFIG_GOLANG_EXTERNAL_BOOTSTRAP_ROOT="%s"\n' "$GO_ROOT" >> .config

# Python 的 PGO 只对目标机有意义，宿主编译机不需要，关掉能省十几分钟。
PYTHON_MAKEFILE=feeds/packages/lang/python/python3/Makefile
if [ -f "$PYTHON_MAKEFILE" ]; then
	sed -i '/^HOST_CONFIGURE_ARGS[[:space:]]*+=/,/^$/s/--enable-optimizations/--disable-optimizations/' "$PYTHON_MAKEFILE"
fi

echo "Go bootstrap root: $GO_ROOT"
"$GO_ROOT/bin/go" version
