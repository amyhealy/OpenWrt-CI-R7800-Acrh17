#!/bin/bash
# SPDX-License-Identifier: MIT
# Copyright (C) 2026 VIKINGYFY

#内核版本：统一锁定到 6.12.123
# ---------------------------------------------------------------------------
#上游 immortalwrt/immortalwrt 的 openwrt-25.12 分支当前 target/linux/generic/kernel-6.12
#还停留在 6.12.121。这里在下载/编译前直接改写版本和 tarball SHA256，
#让两台设备都按 kernel.org 的 linux-6.12.123.tar.xz 编译。
#hash 是 linux-6.12.123.tar.xz 的 SHA256（用于 OpenWrt 下载校验）。
KERNEL_VER="6.12.123"
KERNEL_HASH="392e4f76ff9c70efabf4dc6d35ed340934b8b8c58e1c02fe8e19c53d842d37d5"
KERNEL_MK="./target/linux/generic/kernel-6.12"
if [ -f "$KERNEL_MK" ]; then
	CUR_KVER=$(grep -oP '^LINUX_VERSION-6\.12\s*=\s*\K\S+' "$KERNEL_MK" | head -n 1)
	if [ -n "$CUR_KVER" ]; then
		if [ "6.12$CUR_KVER" != "$KERNEL_VER" ]; then
			sed -i -E "s/^LINUX_VERSION-6\.12\s*=.*/LINUX_VERSION-6.12 = .${KERNEL_VER##*.}/" "$KERNEL_MK"
			sed -i -E '/^LINUX_KERNEL_HASH-6\.12(\.[0-9]+)?\s*=/d' "$KERNEL_MK"
			echo "LINUX_KERNEL_HASH-$KERNEL_VER = $KERNEL_HASH" >> "$KERNEL_MK"
			echo "kernel: 6.12$CUR_KVER -> $KERNEL_VER (hash pinned)"
		else
			echo "kernel: $KERNEL_VER already configured upstream"
		fi
	else
		echo "!! kernel: LINUX_VERSION-6.12 not found in $KERNEL_MK"
	fi
	grep -E '^LINUX_VERSION-6\.12|^LINUX_KERNEL_HASH-6\.12' "$KERNEL_MK" || true
else
	echo "!! kernel: $KERNEL_MK not found; kernel version left unchanged"
fi

#内核补丁覆盖：把仓库 patches/ 下的文件按相对路径覆盖进构建树
# ---------------------------------------------------------------------------
#6.12.123 合入了 6.12.122 的 b53 改动（b53_arl_read 改用 addr），上游
#openwrt-25.12 已有对应修补，而 immortalwrt 还停在 6.12.121 的旧 hunk，
#直接升内核会让 611-04-v6.17-net-dsa-b53-add-support-for-FDB-operations-
#on-5325-5365.patch 的 Hunk #2 冲突。这里用 openwrt/openwrt openwrt-25.12
#同款补丁覆盖它（已对 6.12.123 源码干跑验证可干净应用）。
if [ -d "$GITHUB_WORKSPACE/patches" ] && [ -n "$(find "$GITHUB_WORKSPACE/patches" -type f -print -quit)" ]; then
	echo "patches/ overlay: $(find "$GITHUB_WORKSPACE/patches" -type f | wc -l) file(s)"
	cp -a "$GITHUB_WORKSPACE/patches/." ./
else
	echo "patches/ overlay: none"
fi

#6.12.123 已内置 ipq806x 的 stmmac dwmac1000 校验和修复（上游提交 2dd48c4615），
#旧的 target/linux/ipq806x/patches-6.12/302-net-stmmac-dwmac1000-stop-hardware-
#from-dropping-che.patch 会与内置代码冲突（Hunk #1 FAILED），升到 6.12.123 时移除。
if [ "$KERNEL_VER" = "6.12.123" ]; then
	OBSOLETE_STMMAC_PATCH="./target/linux/ipq806x/patches-6.12/302-net-stmmac-dwmac1000-stop-hardware-from-dropping-che.patch"
	if [ -f "$OBSOLETE_STMMAC_PATCH" ]; then
		rm -f "$OBSOLETE_STMMAC_PATCH"
		echo "kernel: removed obsolete ipq806x stmmac 302 patch (already in 6.12.123)"
	fi
fi

#移除 luci-app-attendedsysupgrade（自编固件不走官方在线升级）
find ./feeds/luci/collections/ -type f -name "Makefile" -exec sed -i "/attendedsysupgrade/d" {} + 2>/dev/null || true

#修改默认主题（collections 里默认是 bootstrap）
find ./feeds/luci/collections/ -type f -name "Makefile" -exec sed -i "s/luci-theme-bootstrap/luci-theme-$WRT_THEME/g" {} + 2>/dev/null || true

#修改 LuCI 刷机页里提示的默认 IP
find ./feeds/luci/modules/luci-mod-system/ -type f -name "flash.js" -exec sed -i "s/192\.168\.[0-9]*\.[0-9]*/$WRT_IP/g" {} + 2>/dev/null || true

#固件版本字符串保持源码原样
# ---------------------------------------------------------------------------
#状态页的版本号原样输出「ImmortalWrt 25.12-SNAPSHOT r0-<commit> / LuCI
#openwrt-25.12 branch <version>」，不再往末尾追加 "<仓库所有者>-<编译时间>"。
#以前这里给 luci-mod-status 的 10_system.js 打过 sed：
#  s/(\(luciversion || ''\))/(\1) + (' \/ $WRT_MARK-$WRT_DATE')/g
#于是版本尾巴变成 "... ~4b4ebd8 / amyhealy-26.12.14-15.00.51"。
#要核对是哪一次构建，看固件文件名和 Release 标签就够了，版本页不再掺进去。
echo "version: LuCI version string left untouched (no build mark appended)"

#无线：保持源码默认，不做任何注入
#ImmortalWrt 25.12 的默认无线由 package/network/config/wifi-scripts/files/lib/wifi/mac80211.uc
#生成（2.4G/5G 分别为 ImmortalWrt / ImmortalWrt-5G，未设密码即开放网络），
#首启后由用户在 LuCI 里自行设置。以前那种 sed 改写 mac80211.uc、再用
#files/etc/uci-defaults 兜底的注入已全部移除。

CFG_FILE="./package/base-files/files/bin/config_generate"
#修改默认 IP 地址
[ -f "$CFG_FILE" ] && sed -i "s/192\.168\.[0-9]*\.[0-9]*/$WRT_IP/g" "$CFG_FILE"
#修改默认主机名（锚点：set system.@system[-1].hostname='ImmortalWrt'）
[ -f "$CFG_FILE" ] && sed -i "s/hostname='[^']*'/hostname='$WRT_NAME'/g" "$CFG_FILE"
#打日志便于在 CI 里核对（首启才生效，编完在固件里看不出来）
echo "system: hostname=$WRT_NAME lan_ip=$WRT_IP (patched into $CFG_FILE)"

#配置文件修改
echo "CONFIG_PACKAGE_luci=y" >> ./.config
echo "CONFIG_LUCI_LANG_zh_Hans=y" >> ./.config
echo "CONFIG_PACKAGE_luci-theme-$WRT_THEME=y" >> ./.config
#argon 锁在 v2.4.8（见 Scripts/Packages.sh），配上 luci-app-argon-config v2.5.0-beta.1
#才是完整一套：设置页在 config 包里，主题本体不内置。
echo "CONFIG_PACKAGE_luci-app-$WRT_THEME-config=y" >> ./.config

#cpufreq：只关 LuCI 调频页面，内核/用户态 cpufreq 一律保留
# ---------------------------------------------------------------------------
#luci-app-cpufreq 不是我们主动装的，是 ImmortalWrt 的 target DEFAULT_PACKAGES
#默认带进来的（target/linux/ipq806x/Makefile 与 ipq40xx/Makefile 都是
#"... automount autocore luci-app-cpufreq"）。
#
#只在 .config 里写 CONFIG_PACKAGE_luci-app-cpufreq=n 不够：DEFAULT_PACKAGES 会同时
#生成 CONFIG_DEFAULT_luci-app-cpufreq=y / CONFIG_MODULE_DEFAULT_...=y，defconfig
#会把 =n 改写回 =m，连带它依赖的 cpufreq 也从 y 降成 m —— 结果 luci 页面没了，
#cpufreq 本体也没进固件（manifest 里查不到 cpufreq 这一行）。
#所以直接从 target 的 DEFAULT_PACKAGES 行里把这个词摘掉，再显式钉住 cpufreq=y。
for TMK in ./target/linux/ipq806x/Makefile ./target/linux/ipq40xx/Makefile; do
	[ -f "$TMK" ] || continue
	if grep -q "luci-app-cpufreq" "$TMK"; then
		sed -i 's/ *luci-app-cpufreq//' "$TMK"
		if grep -q "luci-app-cpufreq" "$TMK"; then
			echo "!! $(basename $(dirname "$TMK")): luci-app-cpufreq still in DEFAULT_PACKAGES"
		else
			echo "target: $(basename $(dirname "$TMK")) DEFAULT_PACKAGES -= luci-app-cpufreq"
		fi
	fi
done

#只去掉「系统 → CPU 频率调节」这个 LuCI 页面
echo "CONFIG_PACKAGE_luci-app-cpufreq=n" >> ./.config
echo "CONFIG_PACKAGE_luci-i18n-cpufreq-zh-cn=n" >> ./.config
#cpufreq 本体必须留着：ImmortalWrt 的 package/emortal/cpufreq 提供调速器初始化和
#/etc/config/cpufreq，内核侧 cpufreq 驱动（cpufreq-dt / qcom nvmem）也在 target
#内核 config 里内建。显式 =y 防止被上面关掉的 luci 前端连带降级。
echo "CONFIG_PACKAGE_cpufreq=y" >> ./.config
echo "cpufreq: luci-app-cpufreq disabled, cpufreq (governor init + kernel drivers) kept"

#引入私有扩展配置
if [ -f "$GITHUB_WORKSPACE/Config/PRIVATE.txt" ]; then
	echo "Applying private configurations from PRIVATE.txt..."
	cat "$GITHUB_WORKSPACE/Config/PRIVATE.txt" >> ./.config
fi

#手动调整的插件
if [ -n "$WRT_PACKAGE" ]; then
	echo -e "$WRT_PACKAGE" >> ./.config
fi

#带入自定义文件（hotplug 等；目录为空时跳过，避免 cp 失败中断构建）
#自定义文件必须落在构建树的 files/ 目录：include/image.mk 里
#  $(call prepare_rootfs,$(mkfs_cur_target_dir),$(TOPDIR)/files)
#只把这个目录合并进最终 rootfs（时机在包安装之后，所以能盖掉包内同名文件）。
#以前 cp 到 "./" 实际落在构建树根 ./usr/...，没人打包，协议表根本进不了固件；
#自查也只看 ./usr/...，日志还显示条目数正常，属于最隐蔽的一类失效。
if [ -d "$GITHUB_WORKSPACE/files" ] && [ -n "$(find "$GITHUB_WORKSPACE/files" -type f -print -quit)" ]; then
	echo "files/ overlay: $(find "$GITHUB_WORKSPACE/files" -type f | wc -l) file(s)"
	mkdir -p ./files
	cp -a "$GITHUB_WORKSPACE/files/." ./files/
	chmod 755 ./files/etc/uci-defaults/* ./files/etc/init.d/* ./files/etc/hotplug.d/net/* 2>/dev/null || true
	[ -f ./files/usr/share/nlbwmon/protocols ] && \
		echo "nlbwmon protocols: $(grep -vc '^$' ./files/usr/share/nlbwmon/protocols) entries"
	[ -f ./files/etc/uci-defaults/99-nlbwmon-rmem ] && \
		echo "nlbwmon: rmem_max uci-defaults staged (netlink conntrack dump buffer fix)"
	[ -f ./files/etc/uci-defaults/99-vnstat-counters ] && \
		echo "vnstat: counter-sync uci-defaults staged (64bit counters + --sync on boot)"
fi

#ACRH17 镜像上限：按真实 ubi 容量放开 19.49 MiB 限制
# ---------------------------------------------------------------------------
#ipq40xx/image/generic.mk 里 asus_rt-ac42u 写着 IMAGE_SIZE := 20439364（19.49 MiB），
#这个值来自 ASUS 原厂 Web 升级页能接受的上限，不是闪存实际空间。
#该机 DTS（qcom-ipq4019-rt-ac42u.dts）里 ubi 分区是 reg = <0x400000 0x7c00000>，
#即 124 MiB 可用，sysupgrade 写的就是这个卷。
#本项目的 ACRH17 本来就走「原厂 → initramfs → sysupgrade」两步（没有 factory 镜像），
#不会经过 ASUS Web 升级页，所以按真实 ubi 容量放开，否则 samba4 / homeproxy
#这套插件根本进不去，Build/check-size 会直接把镜像删掉。
AC42U_MK="./target/linux/ipq40xx/image/generic.mk"
if [ -f "$AC42U_MK" ] && grep -q "define Device/asus_rt-ac42u" "$AC42U_MK"; then
	sed -i '/define Device\/asus_rt-ac42u/,/^endef/ s/IMAGE_SIZE := 20439364/IMAGE_SIZE := 130023424/' "$AC42U_MK"
	if grep -A12 "define Device/asus_rt-ac42u" "$AC42U_MK" | grep -q "IMAGE_SIZE := 130023424"; then
		echo "ipq40xx: asus_rt-ac42u IMAGE_SIZE 19.49 MiB -> 124 MiB (ubi volume)"
	else
		echo "!! ipq40xx: asus_rt-ac42u IMAGE_SIZE not patched; ACRH17 build may fail check-size"
	fi
fi

# nlbwmon：只统计 DHCP 静态租约里的终端，表里不再出现「其他」
# ---------------------------------------------------------------------------
#三项目标：
# 1) 主机表 / 协议表 / IPv6 表 / 明细弹窗只统计「网络 → DHCP/DNS → 静态地址分配」
#    里登记过的终端；
# 2) 不再出现 IP 列写着「其他」的那一行（MAC 全零的无归属记录：休眠设备、ARP
#    过期、路由器自身和上游侧流量都堆在这条上）；
# 3) 同一台设备挂多块网卡时，每块网卡的 IPv6 流量都要算进来，而不是只剩 IPv4。
#
#为什么只能改前端：nlbwmon 本体按 MAC 记账，没有白名单，连 dhcp 配置都不读。
#能统一口径的只有 display.js 的 query()——主机表、协议表、IPv6 表、明细弹窗共用
#这一个取数入口，在循环开头筛一遍，四处显示和合计自动是同一个口径。
#
#多 MAC 的两个坑（第 3 点）：
# a) uci 里一个 host 可以写 option mac 'aa:..' 'bb:..'，RPC 这时返回数组，直接
#    String() 会拼成 "aa:..,bb:.." 这种假 MAC，两块网卡都匹配不上。统一用
#    [].concat 摊平再切。
# b) 更常见的是租约只登记了当次 DHCP 请求的那个 MAC：另一块网卡（或手机随机 MAC）
#    的 IPv6 记录 MAC 不同、IPv6 地址也跟 IPv4 不同源，单靠白名单永远匹配不到，
#    表现就是「这台机器没有 IPv6 流量」。这里把 record(family,mac,ip) 与 LuCI
#    host hints(MAC → ipv4/ipv6) 当成一张二部图，以租约里的 IP/MAC 为种子做连通
#    扩散，同一连通分量里的 IP 和 MAC 全部保留——「同一 IP 多个 MAC」也一并覆盖。
#
#白名单一条都读不到时不过滤，保持原样列出全部终端，避免前端一片空白。
#上游若再改结构，只告警不中断——统计口径失效不该拖垮整个编译。
NLBW_JS=$(find ./feeds/luci -path '*luci-app-nlbwmon/htdocs/luci-static/resources/view/nlbw/display.js' 2>/dev/null | head -n 1)

#ACL：前端要通过 uci RPC 读 /etc/config/dhcp，而 luci-app-nlbwmon 自带的 ACL
#只放开了 uci ["nlbwmon"]。root 登录时是全权，非 root / 受限会话会被拒，
#读不到租约就等于不过滤（所有终端连同「其他」都回来了）。这里补上 dhcp 读权限。
NLBW_ACL=$(find ./feeds/luci -path '*luci-app-nlbwmon/root/usr/share/rpcd/acl.d/*.json' 2>/dev/null | head -n 1)
if [ -n "$NLBW_ACL" ]; then
	if python3 - "$NLBW_ACL" <<'PYEOF'
import json
import sys

p = sys.argv[1]
with open(p, encoding='utf-8') as fh:
    data = json.load(fh)

entry = data.get('luci-app-nlbwmon')
if not isinstance(entry, dict):
    raise SystemExit("ERROR: unexpected ACL layout in %s" % p)

block = entry.setdefault('read', {})
uci = block.setdefault('uci', [])
if 'dhcp' not in uci:
    uci.append('dhcp')

with open(p, 'w', encoding='utf-8', newline='') as fh:
    json.dump(data, fh, indent='\t', ensure_ascii=False)
    fh.write('\n')

print("nlbwmon: acl uci dhcp read granted (%s)" % p)
PYEOF
	then
		echo "nlbwmon: acl patched for dhcp read"
	else
		echo "::warning::nlbwmon: acl not patched; static-lease read may fail for non-root"
	fi
else
	echo "::warning::nlbwmon: acl json not found under feeds/luci"
fi

if [ -n "$NLBW_JS" ]; then
	if python3 - "$NLBW_JS" <<'PYEOF'
import sys

p = sys.argv[1]
src = open(p, encoding='utf-8').read()

pairs = [
# 0) 读静态租约需要 uci 模块
("""'require dom';
""",
 """'require dom';
'require uci';
"""),
# 1) 模块级状态：白名单 + 连通扩散口径 + 租约解析兜底
("""let hostNames = {};
const hostInfo = {};
""",
 """let hostNames = {};
/* DHCP 静态租约白名单：{ ip: {...}, mac: {...}, count: n }。
 * null 表示一条都没配（或 uci / 配置文件都读不出来），这时不过滤，保持原样。 */
let staticLeases = null;
/* 没有静态租约时只在页面提示一次，免得以为统计坏了 */
let leaseHintShown = false;
/* 连通扩散后的口径：种子是租约里的 IP/MAC，同一台设备的多块网卡都并进来。 */
let leaseScope = null;
let leaseScopeHints = -1;

function isStaticLeaseRecord(columns, record) {
\tif (!staticLeases)
\t\treturn true;

\tconst hints = Object.keys(hostInfo).length;

\t/* hostInfo 是异步加载的，加载完要按新的 hints 重建一次口径 */
\tif (!leaseScope || hints !== leaseScopeHints) {
\t\tleaseScope = buildLeaseScope(columns);
\t\tleaseScopeHints = hints;
\t}

\tconst ip = record[columns.ip] ? String(record[columns.ip]).toLowerCase() : '';
\tconst mac = record[columns.mac] ? String(record[columns.mac]).toLowerCase() : '';

\treturn !!(leaseScope.ip[ip] || leaseScope.mac[mac]);
}

/* 从静态租约出发，把「同一台设备的其他网卡」一并纳入。
 *
 * nlbwmon 按 MAC 归属流量：一台机器既插网线又开无线（或手机用随机 MAC），
 * 静态租约里只会登记当次 DHCP 请求的那个 MAC，其余 MAC 的 IPv6 流量记在别的
 * MAC 名下，白名单匹配不上，表现就是「这台机器没有 IPv6 流量」；同一 IP 先后
 * 换过多块网卡时同理。
 *
 * 把流量记录里的 (ip, mac) 与 host hints 的 (ipv4/ipv6, mac) 当作二部图的边，
 * 以租约里的 IP/MAC 为种子做连通扩散，同一连通分量整体保留。 */
function buildLeaseScope(columns) {
\tconst scope = { ip: Object.assign({}, staticLeases.ip), mac: Object.assign({}, staticLeases.mac) };
\tconst links = [];

\ttry {
\t\tfor (let rec of trafficData.data) {
\t\t\tconst ip = rec[columns.ip] ? String(rec[columns.ip]).toLowerCase() : '';
\t\t\tconst mac = rec[columns.mac] ? String(rec[columns.mac]).toLowerCase() : '';

\t\t\tif (ip && mac)
\t\t\t\tlinks.push([ip, mac]);
\t\t}
\t}
\tcatch (e) {}

\tfor (let mac in hostInfo) {
\t\tconst hint = hostInfo[mac];

\t\tif (!hint)
\t\t\tcontinue;

\t\tfor (let addr of [].concat(hint.ipv4 || [], hint.ipv6 || []))
\t\t\tif (addr)
\t\t\t\tlinks.push([String(addr).toLowerCase(), mac.toLowerCase()]);
\t}

\tfor (let round = 0; round < 16; round++) {
\t\tlet changed = false;

\t\tfor (let link of links) {
\t\t\tif (!scope.ip[link[0]] && !scope.mac[link[1]])
\t\t\t\tcontinue;

\t\t\tif (!scope.ip[link[0]]) { scope.ip[link[0]] = true; changed = true; }
\t\t\tif (!scope.mac[link[1]]) { scope.mac[link[1]] = true; changed = true; }
\t\t}

\t\tif (!changed)
\t\t\tbreak;
\t}

\treturn scope;
}

/* uci RPC 没权限时的兜底：直接解析 /etc/config/dhcp。
 * 只认 config host 段里的 option ip / option mac，多值按 uci 引号切词。 */
function parseStaticLeases(text) {
\tconst leases = { ip: {}, mac: {}, count: 0 };
\tlet inHost = false;

\tfor (let line of String(text || '').split('\\n')) {
\t\tline = line.trim();

\t\tif (!line || line.charAt(0) === '#')
\t\t\tcontinue;

\t\tif (/^config\\s+host\\b/.test(line)) { inHost = true; continue; }
\t\tif (/^config\\s+/.test(line)) { inHost = false; continue; }
\t\tif (!inHost)
\t\t\tcontinue;

\t\tconst m = line.match(/^option\\s+(ip|mac)\\s+(.*)$/);

\t\tif (!m)
\t\t\tcontinue;

\t\tfor (let tok of (m[2].match(/'[^']*'|"[^"]*"|\\S+/g) || [])) {
\t\t\tconst v = tok.replace(/^['"]|['"]$/g, '').trim().toLowerCase();

\t\t\tif (!v)
\t\t\t\tcontinue;

\t\t\tif (m[1] === 'ip') { leases.ip[v] = true; leases.count++; }
\t\t\telse { leases.mac[v] = true; leases.count++; }
\t\t}
\t}

\treturn leases;
}

const hostInfo = {};
"""),
# 2) load()：先读静态租约，再取统计数据
("""\tload() {
\t\treturn Promise.all([
\t\t\tthis.loadHosts(),
\t\t\tthis.loadPeriods(),
\t\t\tthis.loadData(),
\t\t\tthis.loadOUI()
\t\t]);
\t},
""",
 """\tload() {
\t\t/* 先把静态租约读进来，后面所有统计口径都以它为准 */
\t\treturn this.loadStaticLeases().then(L.bind(function() {
\t\t\treturn Promise.all([
\t\t\t\tthis.loadHosts(),
\t\t\t\tthis.loadPeriods(),
\t\t\t\tthis.loadData(),
\t\t\t\tthis.loadOUI()
\t\t\t]);
\t\t}, this));
\t},

\t/* /etc/config/dhcp 里的 config host（网络 → DHCP/DNS → 静态地址分配）。
\t * 一个 host 可以绑多个 IP / 多个 MAC，uci RPC 这时返回数组，统一 [].concat
\t * 摊平，避免拼成 "aa:..,bb:.." 这种永远匹配不上的假值。
\t * uci RPC 没权限（ACL 缺 dhcp）或读不出来时，退回直接解析配置文件。
\t * 一条都没配时置 null，调用方据此不过滤。 */
\tloadStaticLeases() {
\t\tfunction absorb(leases, sections) {
\t\t\tfor (let s of sections) {
\t\t\t\tfor (let ip of [].concat(s.ip || []).join(' ').toLowerCase().split(/\\s+/))
\t\t\t\t\tif (ip) { leases.ip[ip] = true; leases.count++; }

\t\t\t\tfor (let mac of [].concat(s.mac || []).join(' ').toLowerCase().split(/\\s+/))
\t\t\t\t\tif (mac) { leases.mac[mac] = true; leases.count++; }
\t\t\t}

\t\t\treturn leases;
\t\t}

\t\treturn L.resolveDefault(uci.load('dhcp'), null).then(function() {
\t\t\tconst leases = { ip: {}, mac: {}, count: 0 };

\t\t\ttry {
\t\t\t\tabsorb(leases, uci.sections('dhcp', 'host'));
\t\t\t}
\t\t\tcatch (e) {
\t\t\t\tleases.count = 0;
\t\t\t}

\t\t\tif (leases.count)
\t\t\t\treturn leases;

\t\t\treturn L.resolveDefault(fs.read('/etc/config/dhcp'), '').then(parseStaticLeases);
\t\t}).then(function(leases) {
\t\t\tstaticLeases = (leases && leases.count) ? leases : null;
\t\t\tleaseScope = null;
\t\t\tleaseScopeHints = -1;

\t\t\treturn staticLeases;
\t\t}).catch(function() {
\t\t\tstaticLeases = null;

\t\t\treturn null;
\t\t});
\t},
"""),
# 3) query()：白名单过滤，主机表 / 协议表 / IPv6 表 / 明细弹窗共用
("""\t\tfor (let record of trafficData.data) {

\t\t\tif (typeof(filter) === 'function' && filter(columns, record) !== true)
\t\t\t\tcontinue;
""",
 """\t\tfor (let record of trafficData.data) {

\t\t\t/* 只留 DHCP 静态租约里的终端（含同一设备的多块网卡）。放在这里过滤，
\t\t\t * 主机表、协议表、IPv6 表和明细弹窗才是同一个口径。 */
\t\t\tif (!isStaticLeaseRecord(columns, record))
\t\t\t\tcontinue;

\t\t\tif (typeof(filter) === 'function' && filter(columns, record) !== true)
\t\t\t\tcontinue;
"""),
# 4) 屏蔽没有归属到终端的记录（MAC 全零，就是旧版里的「其他」）
("""\t\tconst hostData = this.query(
\t\t\tfunction(c, r) {
\t\t\t\treturn (r[c.rx_bytes] > 0 || r[c.tx_bytes] > 0);
\t\t\t},
\t\t\t['mac'],
""",
 """\t\tif (!staticLeases && !leaseHintShown && trafficData.data.length) {
\t\t\tleaseHintShown = true;
\t\t\tui.addNotification(null, E('p', _('No DHCP static lease configured, listing every host.')));
\t\t}

\t\tconst hostData = this.query(
\t\t\tfunction(c, r) {
\t\t\t\t// 屏蔽没有归属到终端的记录（nlbwmon 的 MAC 全零）：这类行就是
\t\t\t\t// 旧版前端里的「其他」，会把休眠设备、路由器自身和上游侧流量
\t\t\t\t// 混成一条，点开也只有一坨分不清的数。
\t\t\t\treturn ((r[c.rx_bytes] > 0 || r[c.tx_bytes] > 0) &&
\t\t\t\t        String(r[c.mac]).toUpperCase() !== '00:00:00:00:00:00');
\t\t\t},
\t\t\t['mac'],
"""),
# 5) key 留给饼图标签（大写好看），明细弹窗的锚点 ref 用数据库原值（小写 MAC / IP），
#    主机名再补一层 rDNS 反查（hostNames 以 IP 为键），无 MAC 时也能显示名字
("""\t\t\tconst mac = rec.mac.toUpperCase();
\t\t\tconst key = (mac !== '00:00:00:00:00:00') ? mac : rec.ip;
\t\t\tconst dns = hostInfo[mac] ? hostInfo[mac].name : null;
""",
 """\t\t\tconst mac = rec.mac.toUpperCase();
\t\t\tconst hasMac = (mac !== '00:00:00:00:00:00');
\t\t\tconst key = hasMac ? mac : rec.ip;
\t\t\t// 明细表拿 href 里的值去比对原始记录（r[c.mac] === key || r[c.ip] === key），
\t\t\t// 而 nlbwmon 的 MAC 是小写、key 是大写，直接比会全部落空，弹窗就剩「无数据」。
\t\t\t// 锚点单独取 ref，保留数据库原值。
\t\t\tconst ref = hasMac ? rec.mac : rec.ip;
\t\t\tconst dns = (hostInfo[mac] ? hostInfo[mac].name : null) || hostNames[rec.ip] || null;
"""),
# 6) IP 列：锚点用 ref，文案仍用大写 MAC（无 MAC 时退回 IP，而不是笼统的「其他」）
("""\t\t\t\t\t'href':         '#' + rec.mac,
\t\t\t\t\t'data-col':     'ip',
\t\t\t\t\t'data-tooltip': _('Source IP')
\t\t\t\t}, (mac !== '00:00:00:00:00:00') ? mac : _('other')),
""",
 """\t\t\t\t\t'href':         '#' + ref,
\t\t\t\t\t'data-col':     'ip',
\t\t\t\t\t'data-tooltip': _('Source IP')
\t\t\t\t}, hasMac ? mac : (rec.ip || _('other'))),
"""),
# 7) 协议列：同一个锚点 ref，否则两列点开的明细不一样
("""\t\t\t\t\t'href':         '#' + rec.mac,
\t\t\t\t\t'data-col':     'layer7',
""",
 """\t\t\t\t\t'href':         '#' + ref,
\t\t\t\t\t'data-col':     'layer7',
"""),
# 8) 饼图配色：换成 Okabe-Ito 7 色（橙/天蓝/青绿/黄/蓝/朱红/粉，色盲友好），
#    按扇区顺序循环使用；替代原来 HSL 从 0° 到 120° 均匀铺开的彩虹配色。
#    同时准备对应的浅色，供 tooltip 悬停行底色用（原来用 hsl(hue,100%,80%)）。
("""const chartRegistry = {};
let trafficPeriods = [];
""",
 """const chartRegistry = {};
/* 饼图配色：Okabe-Ito 色盲友好 7 色循环 */
const NLBW_PIE_PALETTE = ['#e69f00', '#56b4e9', '#009e73', '#f0e442', '#0072b2', '#d55e00', '#cc79a7'];
/* tooltip 悬停行底色：对应主色 22% 混白的浅色，替代原 hsl(hue,100%,80%) */
const NLBW_PIE_HILITE = ['#faeac7', '#daeefa', '#c7eae0', '#fcf9d5', '#c7e0ee', '#f6dcc7', '#f4e2ec'];
let trafficPeriods = [];
"""),
# 9) pie()：自动配色改用固定调色板（label[2] 原来存 hue，现在存悬停底色）
("""\t\tfor (let i = 0; i < data.length; i++) {
\t\t\tif (!data[i].color) {
\t\t\t\tconst hue = 120 / (data.length-1) * i;
\t\t\t\tdata[i].color = 'hsl(%u, 80%%, 50%%)'.format(hue);
\t\t\t\tdata[i].label.push(hue);
\t\t\t}
\t\t}
""",
 """\t\tfor (let i = 0; i < data.length; i++) {
\t\t\tif (!data[i].color) {
\t\t\t\tdata[i].color = NLBW_PIE_PALETTE[i % NLBW_PIE_PALETTE.length];
\t\t\t\tdata[i].label.push(NLBW_PIE_HILITE[i % NLBW_PIE_HILITE.length]);
\t\t\t}
\t\t}
"""),
# 10) tooltip 悬停行高亮：直接用 label[2] 里存的浅色，不再拼 hsl()
("""\t\t\tconst row = findParent(tooltip.text[1], '.tr');
\t\t\tconst hue = tooltip.text[2];

\t\t\tif (row && !isNaN(hue)) {
\t\t\t\trow.style.backgroundColor = 'hsl(%u, 100%%, 80%%)'.format(hue);
\t\t\t\ttooltipEl.row = row;
\t\t\t}
""",
 """\t\t\tconst row = findParent(tooltip.text[1], '.tr');
\t\t\tconst hilite = tooltip.text[2];

\t\t\tif (row && hilite) {
\t\t\t\trow.style.backgroundColor = hilite;
\t\t\t\ttooltipEl.row = row;
\t\t\t}
"""),
# 11) IPv6 页面里写死的 hsl 颜色也映射到同一套调色板：
#     IPv4/纯 IPv4 → 青绿 #009e73，IPv6/纯 IPv6 → 天蓝 #56b4e9，双栈 → 黄 #f0e442
("""\t\t\t\tlabel: ["IPv4: %1024.2mB"],
\t\t\t\tcolor: 'hsl(140, 100%, 50%)'
""",
 """\t\t\t\tlabel: ["IPv4: %1024.2mB"],
\t\t\t\tcolor: '#009e73'
"""),
("""\t\t\t\tlabel: ["IPv6: %1024.2mB"],
\t\t\t\tcolor: 'hsl(180, 100%, 50%)'
""",
 """\t\t\t\tlabel: ["IPv6: %1024.2mB"],
\t\t\t\tcolor: '#56b4e9'
"""),
("""\t\t\t\tlabel: [_('%d IPv4-only hosts')],
\t\t\t\tcolor: 'hsl(140, 100%, 50%)'
""",
 """\t\t\t\tlabel: [_('%d IPv4-only hosts')],
\t\t\t\tcolor: '#009e73'
"""),
("""\t\t\t\tlabel: [_('%d IPv6-only hosts')],
\t\t\t\tcolor: 'hsl(180, 100%, 50%)'
""",
 """\t\t\t\tlabel: [_('%d IPv6-only hosts')],
\t\t\t\tcolor: '#56b4e9'
"""),
("""\t\t\t\tlabel: [_('%d dual-stack hosts')],
\t\t\t\tcolor: 'hsl(50, 100%, 50%)'
""",
 """\t\t\t\tlabel: [_('%d dual-stack hosts')],
\t\t\t\tcolor: '#f0e442'
"""),
]

for old, new in pairs:
	n = src.count(old)
	if n != 1:
		raise SystemExit("ERROR: nlbwmon display.js anchor found %d times, expected 1:\n%s" % (n, old))

for old, new in pairs:
	src = src.replace(old, new)

open(p, 'w', encoding='utf-8', newline='').write(src)

print("nlbwmon: static-lease-only accounting, no 'other' rows, multi-MAC IPv6 kept, detail anchored on raw MAC/IP (%s)" % p)
PYEOF
	then
		echo "nlbwmon: static-lease filter applied"
	else
		echo "::warning::nlbwmon: display.js anchors drifted, static-lease filter skipped"
	fi
else
	echo "::warning::nlbwmon: display.js not found under feeds/luci; static-lease filter skipped"
fi
