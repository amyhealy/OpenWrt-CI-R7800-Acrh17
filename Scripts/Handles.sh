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
# v2.4.8 主题本体（jerrykuku/luci-theme-argon）不含 /etc/config/argon，
# 配置文件在配套的 luci-app-argon-config（jerrykuku/luci-app-argon-config）里，
# 两个包都由 Scripts/Packages.sh 克隆到 ./package/ 下。
ARGON_DIR="$PACKAGE_PATH/luci-app-argon-config"
[ -d "$ARGON_DIR" ] || ARGON_DIR="$PACKAGE_PATH/feeds/luci/luci-app-argon-config"
ARGON_CFG="$ARGON_DIR/root/etc/config/argon"
[ -f "$ARGON_CFG" ] || ARGON_CFG="$PACKAGE_PATH/luci-theme-argon/root/etc/config/argon"
FIX "theme-argon" "$ARGON_DIR" sed -i \
	"s/primary '.*'/primary '#31a1a1'/g; s/'0.2'/'0.5'/g; s/'none'/'bing'/g; s/'600'/'normal'/g" \
	"$ARGON_CFG"
