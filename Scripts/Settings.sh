#!/bin/bash
# SPDX-License-Identifier: MIT
# Copyright (C) 2026 VIKINGYFY

#移除 luci-app-attendedsysupgrade（自编固件不走官方在线升级）
find ./feeds/luci/collections/ -type f -name "Makefile" -exec sed -i "/attendedsysupgrade/d" {} + 2>/dev/null || true

#修改默认主题（collections 里默认是 bootstrap）
find ./feeds/luci/collections/ -type f -name "Makefile" -exec sed -i "s/luci-theme-bootstrap/luci-theme-$WRT_THEME/g" {} + 2>/dev/null || true

#修改 LuCI 刷机页里提示的默认 IP
find ./feeds/luci/modules/luci-mod-system/ -type f -name "flash.js" -exec sed -i "s/192\.168\.[0-9]*\.[0-9]*/$WRT_IP/g" {} + 2>/dev/null || true

#在 LuCI 版本号后追加编译标识，方便核对是哪一次构建
find ./feeds/luci/modules/luci-mod-status/ -type f -name "10_system.js" -exec sed -i "s/(\(luciversion || ''\))/(\1) + (' \/ $WRT_MARK-$WRT_DATE')/g" {} + 2>/dev/null || true

#修改默认 WIFI 账号密码
#官方 ImmortalWrt（openwrt-25.12）：默认 SSID 与密码直接写在无线配置生成脚本里
#  set ${si}.ssid='${defaults?.ssid || "ImmortalWrt"}'
#  set ${si}.key='${defaults?.key || ""}'
#两处锚点在整个文件里各只出现一次，替换安全。
WIFI_UC="./package/network/config/wifi-scripts/files/lib/wifi/mac80211.uc"
if [ -f "$WIFI_UC" ]; then
	sed -i "s/\"ImmortalWrt\"/\"$WRT_SSID\"/; s/|| \"\"}/|| \"$WRT_WORD\"}/" "$WIFI_UC"
fi
#部分分支（如 VIKINGYFY 的 owrt）改用 router-tool 的 defaults 段作为来源，一并改掉
ROUTER_TOOL="./package/emortal/luci-app-router-tool/root/etc/config/router-tool"
[ -f "$ROUTER_TOOL" ] && sed -i "s/ssid '.*'/ssid '$WRT_SSID'/g; s/key '.*'/key '$WRT_WORD'/g" "$ROUTER_TOOL"

CFG_FILE="./package/base-files/files/bin/config_generate"
#修改默认 IP 地址
[ -f "$CFG_FILE" ] && sed -i "s/192\.168\.[0-9]*\.[0-9]*/$WRT_IP/g" "$CFG_FILE"
#修改默认主机名
[ -f "$CFG_FILE" ] && sed -i "s/hostname='.*'/hostname='$WRT_NAME'/g" "$CFG_FILE"

#配置文件修改
echo "CONFIG_PACKAGE_luci=y" >> ./.config
echo "CONFIG_LUCI_LANG_zh_Hans=y" >> ./.config
echo "CONFIG_PACKAGE_luci-theme-$WRT_THEME=y" >> ./.config
#argon v3 起主题自带设置页，旧的 luci-app-argon-config 会与主题抢文件，不能再选
if [ "$WRT_THEME" = "argon" ]; then
	echo "# CONFIG_PACKAGE_luci-app-argon-config is not set" >> ./.config
fi

#引入私有扩展配置
if [ -f "$GITHUB_WORKSPACE/Config/PRIVATE.txt" ]; then
	echo "Applying private configurations from PRIVATE.txt..."
	cat "$GITHUB_WORKSPACE/Config/PRIVATE.txt" >> ./.config
fi

#手动调整的插件
if [ -n "$WRT_PACKAGE" ]; then
	echo -e "$WRT_PACKAGE" >> ./.config
fi

#带入自定义文件（uci-defaults / hotplug 等）
cp -a "$GITHUB_WORKSPACE/files/." ./
#从 Windows 提交时 git 不记录可执行位，这里强制补回，否则 uci-defaults 不会执行
chmod 755 ./etc/uci-defaults/* 2>/dev/null || true
#把编译参数写进 uci-defaults 脚本（首启兜底设置 SSID/密码）
if [ -f "./etc/uci-defaults/99-wifi-defaults" ]; then
	sed -i "s|@@WRT_SSID@@|$WRT_SSID|g; s|@@WRT_WORD@@|$WRT_WORD|g" ./etc/uci-defaults/99-wifi-defaults
fi
