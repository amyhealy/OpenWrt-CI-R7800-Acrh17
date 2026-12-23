#!/bin/bash
# SPDX-License-Identifier: MIT
# Copyright (C) 2026 VIKINGYFY

PACKAGE_PATH="./package"

#修补命令统一入口：FIX <名称> <守卫目录> <命令...>
#守卫目录不存在时直接跳过，保证在 bash -e 下不中断
FIX() {
	local NAME=$1
	local GUARD=$2
	shift 2

	[ -d "$GUARD" ] || return 0

	echo " "
	if "$@"; then
		echo "$NAME has been fixed!"
	else
		echo "$NAME fix failed; continuing!"
	fi
}

#修改 argon 主题字体和颜色
# ---------------------------------------------------------------------------
#主题包直接来自源码 feeds（luci-theme-argon，随源码更新；3.x 起设置页与
# root/etc/config/argon 已内置进主题包，不再有单独的 luci-app-argon-config）。
# feeds install 后包在 ./package/feeds/luci/luci-theme-argon，
# 兼容非 feeds 直接放 ./package/luci-theme-argon 的情况。
ARGON_DIR="$PACKAGE_PATH/feeds/luci/luci-theme-argon"
[ -d "$ARGON_DIR" ] || ARGON_DIR="$PACKAGE_PATH/luci-theme-argon"
ARGON_CFG="$ARGON_DIR/root/etc/config/argon"
FIX "theme-argon" "$ARGON_DIR" sed -i \
	"s/primary '.*'/primary '#31a1a1'/g; s/'0.2'/'0.5'/g; s/'none'/'bing'/g; s/'600'/'normal'/g" \
	"$ARGON_CFG"
