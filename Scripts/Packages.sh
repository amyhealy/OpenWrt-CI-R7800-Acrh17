#!/bin/bash
# SPDX-License-Identifier: MIT
# Copyright (C) 2026 VIKINGYFY

# 自定义插件源：所有启用的定制插件直接取自 amyhealy/packages
# ---------------------------------------------------------------------------
# 仓库顶层每个含 Makefile 的目录就是一个完整包（argon 主题与设置页、nlbwmon、
# luci-app-nlbwmon、vnstat2、luci-app-vnstat2、luci-app-wifihistory 等），
# 以后往 packages 仓库加插件，CI 会自动发现并编入，无需在本项目再复制文件或打补丁。
AMY_PACKAGES_REPO="https://github.com/amyhealy/packages.git"
AMY_PACKAGES_BRANCH="main"

rm -rf ./amy-packages-src
if ! git clone --depth=1 --single-branch --branch "$AMY_PACKAGES_BRANCH" \
	"$AMY_PACKAGES_REPO" ./amy-packages-src; then
	echo "::error::custom packages: clone $AMY_PACKAGES_REPO failed"
	exit 1
fi

CUSTOM_PACKAGES_INSTALLED=""
for PKG_DIR in ./amy-packages-src/*/; do
	[ -f "${PKG_DIR}Makefile" ] || continue
	PKG_NAME=$(basename "$PKG_DIR")

	# 删除上游 feeds 里的同名包目录，避免同名包重复定义或覆盖这份定制
	find ./feeds/luci ./feeds/packages -maxdepth 3 -type d -name "$PKG_NAME" \
		-exec rm -rf {} + 2>/dev/null || true
	rm -rf "./package/$PKG_NAME" \
		"./package/feeds/luci/$PKG_NAME" \
		"./package/feeds/packages/$PKG_NAME"

	cp -a "$PKG_DIR" "./package/$PKG_NAME"
	CUSTOM_PACKAGES_INSTALLED="$CUSTOM_PACKAGES_INSTALLED $PKG_NAME"
	echo "custom package: $PKG_NAME <- amyhealy/packages ($(git -C ./amy-packages-src rev-parse --short HEAD))"
done

rm -rf ./amy-packages-src

if [ -z "$CUSTOM_PACKAGES_INSTALLED" ]; then
	echo "::error::custom packages: no package found in $AMY_PACKAGES_REPO"
	exit 1
fi
echo "custom packages: installed$CUSTOM_PACKAGES_INSTALLED"

# argon 主题与设置页已由 amyhealy/packages 提供（luci-theme-argon 2.4.8 +
# luci-app-argon-config v2.5.0-beta.1），配色/壁纸/默认主题都在包内，不再单独克隆或打补丁。

# DDNSTO（linkease 官方仓库）：一个仓库里同时有 ddnsto 后端和 luci-app-ddnsto，
# feeds 里没有，整仓克隆到 ./package/ddnsto 即可——OpenWrt 会按
# package/<组>/<包>/Makefile 两层结构扫到里面的两个包。
if [ ! -d "./package/ddnsto" ]; then
	git clone --depth=1 --single-branch --branch main \
		https://github.com/linkease/ddnsto-openwrt-package.git "./package/ddnsto" \
		|| echo "!! ddnsto clone failed; luci-app-ddnsto will be missing"
else
	echo "./package/ddnsto already exists; skip cloning DDNSTO"
fi

# homeproxy：整体换成 VIKINGYFY/packages 的 AI Edition 版（前端 + sing-box 内核成对）
# ---------------------------------------------------------------------------
# feeds 里的 luci-app-homeproxy 是照 sing-box 1.12.x 写的（当前 feeds 里是 1.12.25），
# 而 VIKINGYFY/packages 的 20261207 版直接按 sing-box 1.15 的接口做：
#   * LUCI_EXTRA_DEPENDS 写死 sing-box (>= 1.15.0_alpha16-r2)；
#   * 依赖 kmod-nft-queue——新版转发走 nft queue + 内核侧 native tools，
#     不只是 nft-tproxy；
#   * 自带三个 sing-box 补丁，其中 120-add-homeproxy-native-tools 是前端调
#     `sing-box tools ...` 的前提，只有这套内核才有。
# 所以前端和内核必须一起换：只换前端在依赖解析阶段就失败，只换内核则前端功能不全。
HP_REPO="VIKINGYFY/packages"
HP_BRANCH="main"
HP_PKGS="luci-app-homeproxy sing-box"

if [ -d "./package/luci-app-homeproxy" ] && [ -d "./package/sing-box" ]; then
	echo "homeproxy: already taken from $HP_REPO; skip"
else
	rm -rf ./hp-src
	if ! git clone --depth=1 --single-branch --branch "$HP_BRANCH" \
		"https://github.com/$HP_REPO.git" ./hp-src; then
		echo "::error::homeproxy: clone $HP_REPO failed"
		exit 1
	fi

	for P in $HP_PKGS; do
		if [ ! -d "./hp-src/$P" ]; then
			echo "::error::homeproxy: $P not found in $HP_REPO"
			exit 1
		fi
	done

	# feeds 里的同名包必须先删掉（目录 + feeds install 生成的软链），
	# 否则同名包重复定义，feeds 版可能反把这份覆盖回去。
	rm -rf ./feeds/luci/applications/luci-app-homeproxy ./feeds/packages/net/sing-box

	for P in $HP_PKGS; do
		rm -rf "./package/$P" "./package/feeds/luci/$P" "./package/feeds/packages/$P"
		cp -a "./hp-src/$P" "./package/$P"
	done

	rm -rf ./hp-src

	# +flock：25.12 的 feeds 里没有名叫 flock 的包，脚本里的 `flock -n 9` 实际由
	# busybox 的 FLOCK applet 提供（OpenWrt 的 Config-defaults.in 里 default y）。
	# 留着这条依赖会让镜像装配阶段报 “cannot install package luci-app-homeproxy”，
	# 所以树里确实没有 flock 包时把它摘掉；真出现了再保留。
	HP_FLOCK_DIR=$(find ./package ./feeds -maxdepth 4 -type d -name flock \
		-not -path './package/luci-app-homeproxy/*' 2>/dev/null | head -n 1)
	python3 - ./package/luci-app-homeproxy/Makefile ${HP_FLOCK_DIR:+"keep"} <<'PYEOF'
import sys

p = sys.argv[1]
keep = len(sys.argv) > 2 and sys.argv[2] == 'keep'

if keep:
	print("homeproxy: flock package found in tree; +flock dependency kept")
	raise SystemExit(0)

lines = open(p, encoding='utf-8').read().splitlines(True)
out = []
removed = 0

for line in lines:
	if line.strip().rstrip('\\').strip() == '+flock':
		removed += 1
		continue
	out.append(line)

if removed:
	open(p, 'w', encoding='utf-8', newline='').write(''.join(out))

print("homeproxy: +flock dependency dropped (%d line); busybox FLOCK applet covers it" % removed)
PYEOF

	HP_VER=$(grep -m1 '^PKG_VERSION:=' ./package/luci-app-homeproxy/Makefile | cut -d= -f2)
	SB_VER=$(grep -m1 '^PKG_UPSTREAM_VERSION:=' ./package/sing-box/Makefile | cut -d= -f2)
	SB_PATCHES=$(ls ./package/sing-box/patches 2>/dev/null | wc -l)

	# 认一下是不是那份 AI Edition：万一上游换了仓库结构，这里早失败
	if ! grep -q "AI Edition" ./package/luci-app-homeproxy/Makefile; then
		echo "::error::homeproxy: unexpected luci-app-homeproxy in $HP_REPO (no AI Edition marker)"
		exit 1
	fi
	[ -f ./package/sing-box/patches/120-add-homeproxy-native-tools.patch ] && \
		echo "homeproxy: native-tools patch present" || \
		echo "::warning::homeproxy: 120-add-homeproxy-native-tools.patch missing; sing-box tools 可能不可用"

	echo "homeproxy: luci-app-homeproxy $HP_VER + sing-box $SB_VER from $HP_REPO ($SB_PATCHES patches)"
fi

# 需要代理插件时取消下面一行注释（注意 128M NAND 的空间）
# UPDATE_PACKAGE "passwall" "Openwrt-Passwall/openwrt-passwall" "main" "pkg"

#更新软件包版本
UPDATE_VERSION() {
	local PKG_NAME=$1
	local PKG_MARK=${2:-false}
	local PKG_FILES=$(find ./ ./feeds/packages/ -maxdepth 3 -type f -wholename "*/$PKG_NAME/Makefile")

	if [ -z "$PKG_FILES" ]; then
		echo "$PKG_NAME not found!"
		return
	fi

	echo -e "\n$PKG_NAME version update has started!"

	for PKG_FILE in $PKG_FILES; do
		local PKG_REPO=$(grep -Po "PKG_SOURCE_URL:=https://.*github.com/\K[^/]+/[^/]+(?=.*)" $PKG_FILE)
		local PKG_TAG=$(curl -sL "https://api.github.com/repos/$PKG_REPO/releases" | jq -r "map(select(.prerelease == $PKG_MARK)) | first | .tag_name")

		local OLD_VER=$(grep -Po "PKG_VERSION:=\K.*" "$PKG_FILE")
		local OLD_URL=$(grep -Po "PKG_SOURCE_URL:=\K.*" "$PKG_FILE")
		local OLD_FILE=$(grep -Po "PKG_SOURCE:=\K.*" "$PKG_FILE")
		local OLD_HASH=$(grep -Po "PKG_HASH:=\K.*" "$PKG_FILE")

		local PKG_URL=$([[ "$OLD_URL" == *"releases"* ]] && echo "${OLD_URL%/}/$OLD_FILE" || echo "${OLD_URL%/}")

		local NEW_VER=$(echo $PKG_TAG | sed -E 's/[^0-9]+/\./g; s/^\.|\.$//g')
		local NEW_URL=$(echo $PKG_URL | sed "s/\$(PKG_VERSION)/$NEW_VER/g; s/\$(PKG_NAME)/$PKG_NAME/g")
		local NEW_HASH=$(curl -sL "$NEW_URL" | sha256sum | cut -d ' ' -f 1)

		echo "old version: $OLD_VER $OLD_HASH"
		echo "new version: $NEW_VER $NEW_HASH"

		if [[ "$NEW_VER" =~ ^[0-9].* ]] && dpkg --compare-versions "$OLD_VER" lt "$NEW_VER"; then
			sed -i "s/PKG_VERSION:=.*/PKG_VERSION:=$NEW_VER/g" "$PKG_FILE"
			sed -i "s/PKG_HASH:=.*/PKG_HASH:=$NEW_HASH/g" "$PKG_FILE"
			echo "$PKG_FILE version has been updated!"
		else
			echo "$PKG_FILE version is already the latest!"
		fi
	done
}

#UPDATE_VERSION "软件包名" "测试版，true，可选，默认为否"

#引入私有扩展脚本
if [ -f "$GITHUB_WORKSPACE/Scripts/PRIVATE.sh" ]; then
	source "$GITHUB_WORKSPACE/Scripts/PRIVATE.sh"
fi
