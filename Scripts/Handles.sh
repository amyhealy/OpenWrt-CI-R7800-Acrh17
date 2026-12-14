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

#修改 argon 主题主色（v3 主题自带 root/etc/config/argon；只改主色，不动 dark_primary）
FIX "theme-argon" "$PACKAGE_PATH/luci-theme-argon" sed -i \
	"s/option primary '.*'/option primary '#31a1a1'/" \
	"$PACKAGE_PATH/luci-theme-argon/root/etc/config/argon"
