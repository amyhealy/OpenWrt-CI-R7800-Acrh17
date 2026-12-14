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
#files/ 会被 prepare_rootfs 覆盖到最终 rootfs，位置在包安装之后，所以能盖掉包内文件
if [ -d "$GITHUB_WORKSPACE/files" ] && [ -n "$(find "$GITHUB_WORKSPACE/files" -type f -print -quit)" ]; then
	echo "files/ overlay: $(find "$GITHUB_WORKSPACE/files" -type f | wc -l) file(s)"
	cp -a "$GITHUB_WORKSPACE/files/." ./
	chmod 755 ./etc/uci-defaults/* 2>/dev/null || true
	[ -f ./usr/share/nlbwmon/protocols ] && \
		echo "nlbwmon protocols: $(grep -vc '^$' ./usr/share/nlbwmon/protocols) entries"
fi

#ACRH17 镜像上限：按真实 ubi 容量放开 19.49 MiB 限制
# ---------------------------------------------------------------------------
#ipq40xx/image/generic.mk 里 asus_rt-ac42u 写着 IMAGE_SIZE := 20439364（19.49 MiB），
#这个值来自 ASUS 原厂 Web 升级页能接受的上限，不是闪存实际空间。
#该机 DTS（qcom-ipq4019-rt-ac42u.dts）里 ubi 分区是 reg = <0x400000 0x7c00000>，
#即 124 MiB 可用，sysupgrade 写的就是这个卷。
#本项目的 ACRH17 本来就走「原厂 → initramfs → sysupgrade」两步（没有 factory 镜像），
#不会经过 ASUS Web 升级页，所以按真实 ubi 容量放开，否则 samba4 / openclash /
#homeproxy 这套插件根本进不去，Build/check-size 会直接把镜像删掉。
AC42U_MK="./target/linux/ipq40xx/image/generic.mk"
if [ -f "$AC42U_MK" ] && grep -q "define Device/asus_rt-ac42u" "$AC42U_MK"; then
	sed -i '/define Device\/asus_rt-ac42u/,/^endef/ s/IMAGE_SIZE := 20439364/IMAGE_SIZE := 130023424/' "$AC42U_MK"
	if grep -A12 "define Device/asus_rt-ac42u" "$AC42U_MK" | grep -q "IMAGE_SIZE := 130023424"; then
		echo "ipq40xx: asus_rt-ac42u IMAGE_SIZE 19.49 MiB -> 124 MiB (ubi volume)"
	else
		echo "!! ipq40xx: asus_rt-ac42u IMAGE_SIZE not patched; ACRH17 build may fail check-size"
	fi
fi

# nlbwmon：只统计 DHCP 静态租约里的终端
# ---------------------------------------------------------------------------
# 现象一：主机表里什么都有——访客随手连上来的设备、休眠后 ARP 过期的终端、
# 路由器自身和上游侧的地址，末尾还有一条归不了类的「其他」。真正要看的其实
# 是自己在「网络 → DHCP/DNS → 静态地址分配」里登记过的那几台。
#
# nlbwmon 本体没有白名单：它的归属键是 MAC，只要 conntrack 里有流量就记账，
# 连 dhcp 配置都不读。能改的只有前端取数这一层——display.js 的 query() 是主机表、
# 协议表、IPv6 表、明细弹窗共用的唯一取数入口，在它循环开头按白名单筛一遍，
# 四处显示和合计就自动是同一个口径。
#
# 白名单取 /etc/config/dhcp 里的 config host：记录的 IP 命中租约的 ip，或者
# MAC 命中租约的 mac 才留下。带上 MAC 是为了让同一台设备走 IPv6 的流量也算在
# 它头上，不至于只绑了 IPv4 地址就把 IPv6 整段丢掉。一条静态租约都没配时不过滤
# （照旧列出全部终端）。
#
# MAC 这一侧有个坑：一个 host 可以绑多块网卡（option mac 'aa:..' 'bb:..'），
# uci RPC 这时返回的是数组。直接 String() 会被逗号拼成 "aa:..,bb:.." 这么一条
# 假 MAC，白名单里永远匹配不上，于是绑了两块网卡的机器只剩 IPv4 的 IP 命中，
# IPv6 那条全被滤掉（表现为「这台机器没有 IPv6 流量」）。必须 [].concat 摊平。
#
# 现象二：主机表的"IP"列时不时显示成「其他」，点开也只有一堆混在一起的流量。
# nlbwmon 按 MAC 归属终端，ARP / 邻居表查不到就写 00:00:00:00:00:00——设备休眠、
# ARP 过期、NUD 掉到 STALE、路由器自身或上游侧地址都会命中。这类行没有归属，
# 直接整行不显示（表格、两张饼图和合计都吃同一份 hostData，一次全都去掉）。
#
# 说明：上游 openwrt-25.12 的 display.js 与 athena 仓库用的那份结构不同
# （query() 缩进两档、rec.mac.toUpperCase() 出现两处、rDNS 反查已内置），
# 所以这里按 25.12 的实际文本逐段定位，每段都要求唯一命中。
# 上游若再改结构，只告警不中断——统计过滤失效不该拖垮整个编译。
NLBW_JS=$(find ./feeds/luci -path '*luci-app-nlbwmon/htdocs/luci-static/resources/view/nlbw/display.js' 2>/dev/null | head -n 1)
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
# 1) 模块级状态 + 白名单判定
("""let hostNames = {};
const hostInfo = {};
""",
 """let hostNames = {};
/* DHCP 静态租约白名单：{ ip: {...}, mac: {...}, count: n }。
 * null 表示一条都没配（或 uci 读不出来），这时不过滤，保持原样列出全部终端。 */
let staticLeases = null;

function isStaticLeaseRecord(columns, record) {
\tif (!staticLeases)
\t\treturn true;

\tconst ip = record[columns.ip] ? String(record[columns.ip]).toLowerCase() : '';
\tconst mac = record[columns.mac] ? String(record[columns.mac]).toLowerCase() : '';

\treturn !!(staticLeases.ip[ip] || staticLeases.mac[mac]);
}

const hostInfo = {};
"""),
# 2) load()：先把静态租约读进来，再取统计数据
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

\t/* /etc/config/dhcp 里的 config host（网络 → DHCP/DNS → 静态地址分配），
\t * 取 ip 与 mac。一条都没有时置 null，调用方据此不过滤。
\t *
\t * 注意：一个 host 可以绑多个 MAC（option mac 'aa:..' 'bb:..'），uci RPC
\t * 这时返回的是数组，直接 String() 会被逗号拼成一个 "aa:..,bb:.." 的假
\t * MAC，白名单里就永远匹配不上——绑了两块网卡的机器会被当成没有 MAC，
\t * 只剩 IPv4 那条 IP 命中，IPv6 全被滤掉。所以统一用 [].concat 摊平再切。 */
\tloadStaticLeases() {
\t\tconst leases = { ip: {}, mac: {}, count: 0 };

\t\treturn L.resolveDefault(uci.load('dhcp'), null).then(function() {
\t\t\ttry {
\t\t\t\tfor (let s of uci.sections('dhcp', 'host')) {
\t\t\t\t\tfor (let ip of [].concat(s.ip || []).join(' ').toLowerCase().split(/\\s+/))
\t\t\t\t\t\tif (ip) {
\t\t\t\t\t\t\tleases.ip[ip] = true;
\t\t\t\t\t\t\tleases.count++;
\t\t\t\t\t\t}

\t\t\t\t\tfor (let mac of [].concat(s.mac || []).join(' ').toLowerCase().split(/\\s+/))
\t\t\t\t\t\tif (mac) {
\t\t\t\t\t\t\tleases.mac[mac] = true;
\t\t\t\t\t\t\tleases.count++;
\t\t\t\t\t\t}
\t\t\t\t}
\t\t\t}
\t\t\tcatch (e) {
\t\t\t\tleases.count = 0;
\t\t\t}

\t\t\tstaticLeases = leases.count ? leases : null;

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

\t\t\t/* 只留 DHCP 静态租约里的终端：IP 命中租约地址，或 MAC 命中租约网卡
\t\t\t * （后者把同一台设备的 IPv6 流量也带上）。放在这里过滤，主机表、
\t\t\t * 协议表、IPv6 表和明细弹窗才是同一个口径。 */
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
 """\t\tconst hostData = this.query(
\t\t\tfunction(c, r) {
\t\t\t\t// 屏蔽没有归属到终端的记录（nlbwmon 的 MAC 全零）：这类行就是
\t\t\t\t// 旧版前端里的「其他」，会把休眠设备、路由器自身和上游侧流量
\t\t\t\t// 混成一条，点开也只有一坨分不清的数。
\t\t\t\treturn ((r[c.rx_bytes] > 0 || r[c.tx_bytes] > 0) &&
\t\t\t\t        String(r[c.mac]).toUpperCase() !== '00:00:00:00:00:00');
\t\t\t},
\t\t\t['mac'],
"""),
# 5) IP 列没有 MAC 时退回显示地址本身，而不是笼统的「其他」
("""\t\t\t\t}, (mac !== '00:00:00:00:00:00') ? mac : _('other')),
""",
 """\t\t\t\t}, (mac !== '00:00:00:00:00:00') ? mac : (rec.ip || _('other'))),
"""),
]

for old, new in pairs:
	n = src.count(old)
	if n != 1:
		raise SystemExit("ERROR: nlbwmon display.js anchor found %d times, expected 1:\n%s" % (n, old))

for old, new in pairs:
	src = src.replace(old, new)

open(p, 'w', encoding='utf-8', newline='').write(src)

print("nlbwmon: static-lease-only accounting, unknown-MAC rows hidden, detail joins on raw MAC/IP (%s)" % p)
PYEOF
	then
		echo "nlbwmon: static-lease filter applied"
	else
		echo "::warning::nlbwmon: display.js anchors drifted, static-lease filter skipped"
	fi
else
	echo "::warning::nlbwmon: display.js not found under feeds/luci; static-lease filter skipped"
fi
