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
# 配置文件在 luci-app-argon-config 包里（root/etc/config/argon），v2.4.8 的主题
# 仓库里没有内嵌 config 包——照抄 athena 那种 "$PACKAGE_PATH/luci-theme-argon/
# luci-app-argon-config/root/etc/config/argon" 的路径在 v2.4.8 上是不存在的，
# sed 会直接报 "No such file"，FIX 只会打印一行 fix failed，配色永远不会生效。
# 这里指向真实路径，并把嵌套旧路径作为兜底（万一以后又改用带内嵌包的版本）。
ARGON_CFG="$PACKAGE_PATH/luci-app-argon-config/root/etc/config/argon"
[ -f "$ARGON_CFG" ] || ARGON_CFG="$PACKAGE_PATH/luci-theme-argon/luci-app-argon-config/root/etc/config/argon"
FIX "theme-argon" "$PACKAGE_PATH/luci-app-argon-config" sed -i \
	"s/primary '.*'/primary '#31a1a1'/g; s/'0.2'/'0.5'/g; s/'none'/'bing'/g; s/'600'/'normal'/g" \
	"$ARGON_CFG"
