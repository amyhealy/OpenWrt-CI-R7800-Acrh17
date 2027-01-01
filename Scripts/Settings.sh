#!/bin/bash
# SPDX-License-Identifier: MIT
# Copyright (C) 2026 VIKINGYFY

#内核版本：使用上游 immortalwrt/immortalwrt 的 master 分支，当前为 Linux 6.18
#（target/linux/generic/kernel-6.18，ipq806x / ipq40xx 的 KERNEL_PATCHVER 均为 6.18）。
#这里不再改写版本号/tarball SHA256，也不再覆盖内核补丁（原 patches/ overlay 已移除），
#内核随上游 master 更新。
KERNEL_MK="./target/linux/generic/kernel-6.18"
if [ -f "$KERNEL_MK" ]; then
	grep -E '^LINUX_VERSION-6\.18|^LINUX_KERNEL_HASH-6\.18' "$KERNEL_MK" || true
else
	echo "!! kernel: $KERNEL_MK not found; check WRT_BRANCH is master (6.18)"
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
#主题锁定 jerrykuku/luci-theme-argon v2.4.8 + luci-app-argon-config v2.5.0-beta.1
#（由 amyhealy/packages 提供，见 Scripts/Packages.sh）；v2 系列设置页在单独的 config 包里
echo "CONFIG_PACKAGE_luci-theme-$WRT_THEME=y" >> ./.config
echo "CONFIG_PACKAGE_luci-app-$WRT_THEME-config=y" >> ./.config
#默认主题 Argon：collections 默认依赖已改成 luci-theme-argon，且主题包自带的
#30_luci-theme-argon 与包内自带的 uci-defaults/99-argon-default-theme 首启都会写
#luci.main.mediaurlbase=/luci-static/argon
echo "theme: default LuCI theme = Argon (luci-theme-argon 2.4.8)"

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

# 服务菜单排序（只处理仍在 feeds / 外部源里的入口）
# ---------------------------------------------------------------------------
# nlbwmon(11)、vnstat2(12)、wifihistory(16) 的菜单 key 与 order 已由
# amyhealy/packages 中对应包自带（含从「状态」搬到「服务」）；这里只调整
# homeproxy(10)、wol(13)、upnp(14) 以及旧式 Lua controller 注册的 ddnsto(15)。
echo "menu order: patching Services entries (homeproxy 10, wol 13, upnp 14, ddnsto 15)"
if python3 - <<'PYEOF'
import json
import os
import re

errors = []

def load_json(path):
    with open(path, encoding='utf-8') as fh:
        return json.load(fh)

def save_json(path, data):
    with open(path, 'w', encoding='utf-8', newline='') as fh:
        json.dump(data, fh, indent='\t', ensure_ascii=False)
        fh.write('\n')

json_targets = [
    ('admin/services/homeproxy', 10, [
        './package/luci-app-homeproxy/root/usr/share/luci/menu.d/luci-app-homeproxy.json',
        './feeds/luci/applications/luci-app-homeproxy/root/usr/share/luci/menu.d/luci-app-homeproxy.json',
    ]),
    ('admin/services/wol', 13, [
        './feeds/luci/applications/luci-app-wol/root/usr/share/luci/menu.d/luci-app-wol.json',
    ]),
    ('admin/services/upnp', 14, [
        './feeds/luci/applications/luci-app-upnp/root/usr/share/luci/menu.d/luci-app-upnp.json',
    ]),
]

changed = []
for key, order, paths in json_targets:
    path = next((p for p in paths if os.path.isfile(p)), None)
    if not path:
        errors.append("menu json missing for %s" % key)
        continue
    data = load_json(path)
    entry = data.get(key)
    if not isinstance(entry, dict):
        errors.append("menu key %s missing in %s" % (key, path))
        continue
    if entry.get('order') != order:
        entry['order'] = order
        save_json(path, data)
        changed.append("%s=%d" % (key, order))

# ddnsto 使用 Lua controller 注册菜单项，order 是 entry() 最后一个参数
ddnsto = next((p for p in [
    './package/ddnsto/luci-app-ddnsto/luasrc/controller/ddnsto.lua',
    './feeds/luci/applications/luci-app-ddnsto/luasrc/controller/ddnsto.lua',
] if os.path.isfile(p)), None)
if not ddnsto:
    errors.append("ddnsto controller lua not found")
else:
    with open(ddnsto, encoding='utf-8') as fh:
        text = fh.read()
    pat = re.compile(r'(entry\(\s*\{\s*"admin"\s*,\s*"services"\s*,\s*"ddnsto"\s*\}\s*,\s*firstchild\(\)\s*,\s*_\([^)]*\)\s*,\s*)\d+(\s*\))')
    new_text, n = pat.subn(r'\g<1>15\2', text)
    if n != 1:
        errors.append("ddnsto entry order anchor matched %d times in %s" % (n, ddnsto))
    elif new_text != text:
        with open(ddnsto, 'w', encoding='utf-8', newline='') as fh:
            fh.write(new_text)
        changed.append("admin/services/ddnsto=15")

if errors:
    for e in errors:
        print("!! menu order: " + e)
    raise SystemExit(1)

print("menu order: " + ("updated " + ", ".join(changed) if changed else "already up to date"))
PYEOF
then
	echo "menu order: Services entries sorted (HomeProxy / Wake on LAN / UPnP IGD & PCP / DDNSTO)"
else
	echo "::warning::menu order: patch failed; service entries keep upstream order"
fi

# 状态页 DHCP 租约按 IPv4 地址数值排序
# ---------------------------------------------------------------------------
#LuCI 主界面（状态 → 概览）的「DHCP 租约」由 luci-mod-status 的 40_dhcp.js 渲染，
#它直接按 luci-rpc getDHCPLeases 返回顺序展示（dnsmasq/odhcpd 的分配顺序），
#不是 IPv4 顺序。这里在 renderLeases() 里把 DHCPv4 租约复制一份后按 IPv4 数值
#升序排列（192.168.10.2 在 192.168.10.10 之前，不按字符串比较）；地址缺失或
#非法的租约排最后并保持相对顺序。
#只改状态概览页；「网络 → DHCP/DNS」设置页(luci-mod-network/dhcp.js)不受影响。
DHCP_LEASES_JS=$(find ./feeds/luci -path '*luci-mod-status/htdocs/luci-static/resources/view/status/include/40_dhcp.js' 2>/dev/null | head -n 1)
if [ -n "$DHCP_LEASES_JS" ]; then
	if python3 - "$DHCP_LEASES_JS" <<'PYEOF'
import sys

p = sys.argv[1]
src = open(p, encoding='utf-8').read()

if 'sortLeasesByIPv4' in src:
    print("dhcp leases: IPv4 sort already applied, skipped (%s)" % p)
    raise SystemExit(0)

helpers = """/* DHCPv4 租约按 IPv4 地址数值升序显示（192.168.10.2 在 192.168.10.10 之前）；
 * 地址缺失或非法的租约排在最后，互不改变相对顺序。 */
function ipv4LeaseSortKey(lease) {
\tconst m = String((lease && lease.ipaddr) || '').trim().match(/^(\\d{1,3})\\.(\\d{1,3})\\.(\\d{1,3})\\.(\\d{1,3})$/);

\tif (!m)
\t\treturn null;

\tconst o = m.slice(1).map(Number);

\tif (o.some(n => n > 255))
\t\treturn null;

\treturn ((o[0] << 24) | (o[1] << 16) | (o[2] << 8) | o[3]) >>> 0;
}

function sortLeasesByIPv4(a, b) {
\tconst ka = ipv4LeaseSortKey(a), kb = ipv4LeaseSortKey(b);

\tif (ka == null || kb == null)
\t\treturn ka == null ? (kb == null ? 0 : 1) : -1;

\treturn ka - kb;
}

return baseclass.extend({"""

pairs = [
("""return baseclass.extend({
\ttitle: _('DHCP Leases'),
""",
 helpers + """
\ttitle: _('DHCP Leases'),
"""),
("""\trenderLeases(leaseinfo, hosts, macaddr) {
\t\tconst leases4 = leaseinfo.dhcp_leases4;
""",
 """\trenderLeases(leaseinfo, hosts, macaddr) {
\t\tconst leases4 = [...leaseinfo.dhcp_leases4].sort(sortLeasesByIPv4);
"""),
]

for old, new in pairs:
    n = src.count(old)
    if n != 1:
        raise SystemExit("ERROR: 40_dhcp.js anchor found %d times, expected 1:\n%s" % (n, old))

for old, new in pairs:
    src = src.replace(old, new)

open(p, 'w', encoding='utf-8', newline='').write(src)
print("dhcp leases: Active DHCPv4 Leases sorted by IPv4 address (%s)" % p)
PYEOF
	then
		echo "dhcp leases: status page Active DHCPv4 Leases sorted by IPv4 address"
	else
		echo "::warning::dhcp leases: 40_dhcp.js anchor drifted; IPv4 sort skipped"
	fi
else
	echo "::warning::dhcp leases: 40_dhcp.js not found under feeds/luci; IPv4 sort skipped"
fi
# ---------------------------------------------------------------------------
# 已连接站点（状态页 + 无线概况）：「网络」列显示 phyX apY，先按 phy/ap 再按主机 IPv4 排序
# ---------------------------------------------------------------------------
#状态页（状态 → 概览）的「已连接站点」由 luci-mod-status 的 60_wifi.js 渲染，
#无线概况（网络 → 无线）的「已连接站点」由 luci-mod-network 的 wireless.js 渲染。
#两处都把「网络」列的名称换成接口名 phyX apY（phy0-ap0 → phy0 ap0），并改为：
#先按 phy 编号、再按 ap 编号升序（phy0 ap0 → phy0 ap1 → phy1 ap0），同一接入点
#内按主机 IPv4 数值升序（192.168.10.2 在 192.168.10.10 之前）；名称或地址缺失、
#地址非法的行排在最后，最后按接口名、MAC 兜底。
WIFI_STATIONS_JS=$(find ./feeds/luci -path '*luci-mod-status/htdocs/luci-static/resources/view/status/include/60_wifi.js' 2>/dev/null | head -n 1)
if [ -n "$WIFI_STATIONS_JS" ]; then
	if python3 - "$WIFI_STATIONS_JS" <<'PYEOF'
import sys

p = sys.argv[1]
src = open(p, encoding='utf-8').read()

if 'compareWifiApRows' in src:
    print("wifi stations: phy/ap rename + sort already applied, skipped (%s)" % p)
    raise SystemExit(0)

helpers = """/* 已连接站点：「网络」列显示为接口名 phyX apY（phy0-ap0 → phy0 ap0）；
 * 排序先按 phy 编号、再按 ap 编号升序，同一接入点内按主机 IPv4 数值升序；
 * 名称或 IPv4 缺失、非法的排在最后，最后按接口名、MAC 兜底。 */
function wifiApLabel(net) {
\tconst ifname = String((net && net.getIfname && net.getIfname()) || '').trim();

\tif (ifname)
\t\treturn ifname.replace(/-/g, ' ');

\treturn String((net && ((net.getActiveSSID && net.getActiveSSID()) || (net.getSSID && net.getSSID()) || (net.getActiveBSSID && net.getActiveBSSID()))) || '').trim();
}

function wifiApSortKey(label) {
\tconst m = String(label || '').match(/^phy(\\d+)\\s+ap(\\d+)$/i);

\treturn m ? [ Number(m[1]), Number(m[2]) ] : null;
}

function wifiIPv4SortKey(ip) {
\tconst m = String(ip || '').trim().match(/^(\\d{1,3})\\.(\\d{1,3})\\.(\\d{1,3})\\.(\\d{1,3})$/);

\tif (!m)
\t\treturn null;

\tconst o = m.slice(1).map(Number);

\tif (o.some(n => n > 255))
\t\treturn null;

\treturn ((o[0] << 24) | (o[1] << 16) | (o[2] << 8) | o[3]) >>> 0;
}

function compareWifiApRows(a, b) {
\tconst ka = wifiApSortKey(a.label), kb = wifiApSortKey(b.label);

\tif (ka || kb) {
\t\tif (!ka)
\t\t\treturn 1;
\t\tif (!kb)
\t\t\treturn -1;
\t\tif (ka[0] !== kb[0])
\t\t\treturn ka[0] - kb[0];
\t\tif (ka[1] !== kb[1])
\t\t\treturn ka[1] - kb[1];
\t}
\telse if (a.label !== b.label) {
\t\tif (!a.label)
\t\t\treturn 1;
\t\tif (!b.label)
\t\t\treturn -1;

\t\tconst c = a.label.localeCompare(b.label, undefined, { numeric: true, sensitivity: 'base' });
\t\tif (c)
\t\t\treturn c;
\t}

\tif (a.ipv4 !== b.ipv4) {
\t\tif (a.ipv4 == null)
\t\t\treturn 1;
\t\tif (b.ipv4 == null)
\t\t\treturn -1;

\t\treturn a.ipv4 - b.ipv4;
\t}

\tconst c = String(a.ifname || '').localeCompare(String(b.ifname || ''), undefined, { numeric: true, sensitivity: 'base' });
\treturn c || String(a.mac || '').localeCompare(String(b.mac || ''));
}

return baseclass.extend({"""

pairs = [
("""return baseclass.extend({""", helpers),
("""\t\t\t\t\t\tE('span', {}, [
\t\t\t\t\t\t\t' ', networks[i].getShortName(),
\t\t\t\t\t\t\tE('small', {}, [ ' (', networks[i].getIfname(), ')' ]),
\t\t\t\t\t\t\tbss.security ? E('br') : null,""",
 """\t\t\t\t\t\tE('span', {}, [
\t\t\t\t\t\t\t' ', wifiApLabel(networks[i]),
\t\t\t\t\t\t\tbss.security ? E('br') : null,"""),
("""\t\tconst rows = [];

\t\tfor (let i = 0; i < networks.length; i++) {""",
 """\t\tconst rowEntries = [];

\t\tfor (let i = 0; i < networks.length; i++) {"""),
("""\t\t\t\trows.push(row);""",
 """\t\t\t\trowEntries.push({
\t\t\t\t\trow: row,
\t\t\t\t\tlabel: wifiApLabel(networks[i]),
\t\t\t\t\tifname: String(networks[i].getIfname() || ''),
\t\t\t\t\tipv4: wifiIPv4SortKey(ipv4),
\t\t\t\t\tmac: String(bss.mac || '')
\t\t\t\t});"""),
("""\t\tcbi_update_table(assoclist, rows, E('em', _('No information available')));""",
 """\t\trowEntries.sort(compareWifiApRows);

\t\tcbi_update_table(assoclist, rowEntries.map(e => e.row), E('em', _('No information available')));"""),
]

for old, new in pairs:
    n = src.count(old)
    if n != 1:
        raise SystemExit("ERROR: 60_wifi.js anchor found %d times, expected 1:\n%s" % (n, old))

for old, new in pairs:
    src = src.replace(old, new)

open(p, 'w', encoding='utf-8', newline='').write(src)
print("wifi stations: Associated Stations named phyX apY, sorted by phy/ap then IPv4 (%s)" % p)
PYEOF
	then
		echo "wifi stations: status page Associated Stations named phyX apY, sorted by phy/ap then IPv4"
	else
		echo "::warning::wifi stations: 60_wifi.js anchor drifted; phy/ap rename + sort skipped"
	fi
else
	echo "::warning::wifi stations: 60_wifi.js not found under feeds/luci; phy/ap rename + sort skipped"
fi

# ---------------------------------------------------------------------------
# 无线概况「已连接站点」：网络列显示 phyX apY，先按 phy/ap 再按主机 IPv4 排序
# ---------------------------------------------------------------------------
WIRELESS_VIEW_JS=$(find ./feeds/luci -path '*luci-mod-network/htdocs/luci-static/resources/view/network/wireless.js' 2>/dev/null | head -n 1)
if [ -n "$WIRELESS_VIEW_JS" ]; then
	if python3 - "$WIRELESS_VIEW_JS" <<'PYEOF'
import sys

p = sys.argv[1]
src = open(p, encoding='utf-8').read()

if 'compareWifiApRows' in src:
    print("wireless overview: phy/ap rename + sort already applied, skipped (%s)" % p)
    raise SystemExit(0)

helpers = """/* 已连接站点：「网络」列显示为接口名 phyX apY（phy0-ap0 → phy0 ap0）；
 * 排序先按 phy 编号、再按 ap 编号升序，同一接入点内按主机 IPv4 数值升序；
 * 名称或 IPv4 缺失、非法的排在最后，最后按接口名、MAC 兜底。 */
function wifiApLabel(net) {
\tconst ifname = String((net && net.getIfname && net.getIfname()) || '').trim();

\tif (ifname)
\t\treturn ifname.replace(/-/g, ' ');

\treturn String((net && ((net.getActiveSSID && net.getActiveSSID()) || (net.getSSID && net.getSSID()) || (net.getActiveBSSID && net.getActiveBSSID()))) || '').trim();
}

function wifiApSortKey(label) {
\tconst m = String(label || '').match(/^phy(\\d+)\\s+ap(\\d+)$/i);

\treturn m ? [ Number(m[1]), Number(m[2]) ] : null;
}

function wifiIPv4SortKey(ip) {
\tconst m = String(ip || '').trim().match(/^(\\d{1,3})\\.(\\d{1,3})\\.(\\d{1,3})\\.(\\d{1,3})$/);

\tif (!m)
\t\treturn null;

\tconst o = m.slice(1).map(Number);

\tif (o.some(n => n > 255))
\t\treturn null;

\treturn ((o[0] << 24) | (o[1] << 16) | (o[2] << 8) | o[3]) >>> 0;
}

function compareWifiApRows(a, b) {
\tconst ka = wifiApSortKey(a.label), kb = wifiApSortKey(b.label);

\tif (ka || kb) {
\t\tif (!ka)
\t\t\treturn 1;
\t\tif (!kb)
\t\t\treturn -1;
\t\tif (ka[0] !== kb[0])
\t\t\treturn ka[0] - kb[0];
\t\tif (ka[1] !== kb[1])
\t\t\treturn ka[1] - kb[1];
\t}
\telse if (a.label !== b.label) {
\t\tif (!a.label)
\t\t\treturn 1;
\t\tif (!b.label)
\t\t\treturn -1;

\t\tconst c = a.label.localeCompare(b.label, undefined, { numeric: true, sensitivity: 'base' });
\t\tif (c)
\t\t\treturn c;
\t}

\tif (a.ipv4 !== b.ipv4) {
\t\tif (a.ipv4 == null)
\t\t\treturn 1;
\t\tif (b.ipv4 == null)
\t\t\treturn -1;

\t\treturn a.ipv4 - b.ipv4;
\t}

\tconst c = String(a.ifname || '').localeCompare(String(b.ifname || ''), undefined, { numeric: true, sensitivity: 'base' });
\treturn c || String(a.mac || '').localeCompare(String(b.mac || ''));
}

return view.extend({"""

pairs = [
("""return view.extend({""", helpers),
("""\t\t\t\t\tE('span', [
\t\t\t\t\t\t` ${bss.network.getShortName()} `,
\t\t\t\t\t\tE('small', `(${bss.network.getIfname()})`),
\t\t\t\t\t\tbss.security ? E('br') : null,""",
 """\t\t\t\t\tE('span', [
\t\t\t\t\t\t` ${wifiApLabel(bss.network)} `,
\t\t\t\t\t\tbss.security ? E('br') : null,"""),
("""\t\tlet trows = [];""",
 """\t\tconst rowEntries = [];"""),
("""\t\t\ttrows.push(row);""",
 """\t\t\trowEntries.push({
\t\t\t\trow: row,
\t\t\t\tlabel: wifiApLabel(bss.network),
\t\t\t\tifname: String(bss.network.getIfname() || ''),
\t\t\t\tipv4: wifiIPv4SortKey(ipv4),
\t\t\t\tmac: String(bss.mac || '')
\t\t\t});"""),
("""\t\tcbi_update_table(table, trows, E('em', _('No information available')));""",
 """\t\trowEntries.sort(compareWifiApRows);

\t\tcbi_update_table(table, rowEntries.map(e => e.row), E('em', _('No information available')));"""),
]

for old, new in pairs:
    n = src.count(old)
    if n != 1:
        raise SystemExit("ERROR: wireless.js anchor found %d times, expected 1:\n%s" % (n, old))

for old, new in pairs:
    src = src.replace(old, new)

open(p, 'w', encoding='utf-8', newline='').write(src)
print("wireless overview: Associated Stations named phyX apY, sorted by phy/ap then IPv4 (%s)" % p)
PYEOF
	then
		echo "wireless overview: Associated Stations named phyX apY, sorted by phy/ap then IPv4"
	else
		echo "::warning::wireless overview: wireless.js anchor drifted; phy/ap rename + sort skipped"
	fi
else
	echo "::warning::wireless overview: wireless.js not found under feeds/luci; phy/ap rename + sort skipped"
fi

# HomeProxy + MetaCubeXD：面板换成 MetaCubeXD，并启用 sing-box 原生 Clash REST API
# ---------------------------------------------------------------------------
# homeproxy 包（VIKINGYFY/packages）自带的面板与 update_resources.sh 会在首次联网更新时
# 覆盖 /etc/homeproxy/dashboard，且 generate_client.uc 只开 sing-box 原生 api，没有
# MetaCubeXD 依赖的 Clash REST API（/proxies、/connections 等）。这里在编译前直接改
# 包内文件，随固件一起打包：
#   1) dashboard/ 替换为 MetaCubeXD v1.281.1（官方 compressed-dist.tgz，固定 SHA256），
#      config.js 按当前访问主机名动态连接 9090，并写 .metacubexd-custom 作为标记；
#   2) generate_client.uc 在启用面板时追加 experimental.clash_api（0.0.0.0:9090，
#      secret 复用 dashboard_secret，允许跨域）；
#   3) update_resources.sh 发现 .metacubexd-custom 后不再下载 sing-box 官方面板覆盖。
# 面板入口：http://<设备IP>:<dashboard_port>/dashboard/（LuCI HomeProxy 的「打开面板」）。
HP_DIR=""
for _hp in ./package/luci-app-homeproxy ./package/packages/luci-app-homeproxy ./package/viking/luci-app-homeproxy; do
	if [ -f "$_hp/root/etc/homeproxy/scripts/generate_client.uc" ]; then
		HP_DIR="$_hp"
		break
	fi
done
if [ -z "$HP_DIR" ]; then
	echo "!! homeproxy: package not found; MetaCubeXD dashboard NOT installed"
	exit 1
fi
HP_ETC="$HP_DIR/root/etc/homeproxy"
MCXD_VERSION="v1.281.1"
MCXD_URL="https://github.com/MetaCubeX/metacubexd/releases/download/$MCXD_VERSION/compressed-dist.tgz"
MCXD_SHA256="fc9da9bdeebfad817584379cb955d38188417a961e3ba2f0a345de1cdf9b0b1e"
MCXD_ARCHIVE="$(mktemp)"
if ! curl -fsSL --retry 3 --connect-timeout 10 "$MCXD_URL" -o "$MCXD_ARCHIVE"; then
	echo "!! homeproxy: failed to download MetaCubeXD $MCXD_VERSION"
	exit 1
fi
if ! echo "$MCXD_SHA256  $MCXD_ARCHIVE" | sha256sum -c - >/dev/null 2>&1; then
	echo "!! homeproxy: MetaCubeXD archive checksum mismatch"
	exit 1
fi
rm -rf "$HP_ETC/dashboard"
mkdir -p "$HP_ETC/dashboard"
if ! tar -xzf "$MCXD_ARCHIVE" -C "$HP_ETC/dashboard" --no-same-owner; then
	echo "!! homeproxy: failed to extract MetaCubeXD $MCXD_VERSION"
	exit 1
fi
rm -f "$MCXD_ARCHIVE"
cat > "$HP_ETC/dashboard/config.js" <<'EOF_HP_MCXD'
(function () {
  var host = window.location.hostname;
  if (host.indexOf(':') >= 0 && host.charAt(0) !== '[') host = '[' + host + ']';
  var backend = window.location.protocol + '//' + host + ':9090';
  window.__METACUBEXD_CONFIG__ = { defaultBackendURL: backend, githubToken: '' };
})();
EOF_HP_MCXD
printf '%s\nsource=https://github.com/MetaCubeX/metacubexd/releases/tag/%s\n' "$MCXD_VERSION" "$MCXD_VERSION" > "$HP_ETC/dashboard/.metacubexd-custom"
chmod -R a+rX "$HP_ETC/dashboard"
if [ ! -s "$HP_ETC/dashboard/index.html" ] || [ ! -s "$HP_ETC/dashboard/config.js" ]; then
	echo "!! homeproxy: MetaCubeXD dashboard files incomplete"
	exit 1
fi
echo "homeproxy: MetaCubeXD $MCXD_VERSION installed into $HP_ETC/dashboard"

# generate_client.uc 追加 experimental.clash_api（Clash REST API）
python3 - "$HP_ETC/scripts/generate_client.uc" <<'PY_HP_CLASH_API' || exit 1
import sys

path = sys.argv[1]
with open(path, encoding='utf-8') as f:
    src = f.read()

if 'clash_api' in src:
    print('homeproxy: clash_api already present')
    raise SystemExit(0)

anchor = "if (!ARGV[0] && system('mkdir -p ' + RUN_DIR) !== 0)"
block = """/* 兼容 Clash API：为 MetaCubeXD 面板额外启用 sing-box 原生 Clash REST API（端口 9090） */
if (dashboard_enabled) {
\tconfig.experimental = {
\t\tclash_api: {
\t\t\texternal_controller: '0.0.0.0:9090',
\t\t\tsecret: dashboard_secret ? dashboard_secret : '',
\t\t\tdefault_mode: 'Rule',
\t\t\taccess_control_allow_origin: ['*']
\t\t}
\t};
}

"""

if src.count(anchor) != 1:
    raise SystemExit('homeproxy: generate_client.uc anchor not found; clash_api NOT patched')

src = src.replace(anchor, block + anchor, 1)
if "external_controller: '0.0.0.0:9090'" not in src:
    raise SystemExit('homeproxy: clash_api readback verification failed')

with open(path, 'w', encoding='utf-8', newline='') as f:
    f.write(src)
print('homeproxy: clash_api (0.0.0.0:9090) patched into generate_client.uc')
PY_HP_CLASH_API

# update_resources.sh：存在 .metacubexd-custom 时跳过官方面板更新
python3 - "$HP_ETC/scripts/update_resources.sh" <<'PY_HP_KEEP_MCXD' || exit 1
import sys

path = sys.argv[1]
with open(path, encoding='utf-8') as f:
    src = f.read()

if '.metacubexd-custom' in src:
    print('homeproxy: update_resources.sh already keeps MetaCubeXD')
    raise SystemExit(0)

old = 'update_resource dashboard "$DASHBOARD_SOURCE" "$DASHBOARD_VERSION_URL"'
new = ('if [ ! -f "$DASHBOARD_DIR/.metacubexd-custom" ]; then\n'
       '\tupdate_resource dashboard "$DASHBOARD_SOURCE" "$DASHBOARD_VERSION_URL"\n'
       'fi')

if src.count(old) != 1:
    raise SystemExit('homeproxy: update_resources.sh anchor not found; dashboard keep-guard NOT patched')

src = src.replace(old, new, 1)
if '$DASHBOARD_DIR/.metacubexd-custom' not in src:
    raise SystemExit('homeproxy: update_resources.sh readback verification failed')

with open(path, 'w', encoding='utf-8', newline='') as f:
    f.write(src)
print('homeproxy: update_resources.sh skips official dashboard overwrite when MetaCubeXD is present')
PY_HP_KEEP_MCXD

# HomeProxy 资源管理去掉「仪表盘」条目（面板固定使用随固件打包的 MetaCubeXD）
python3 - "$HP_DIR" <<'PY_HP_NO_DASHBOARD' || exit 1
import os, sys

base = sys.argv[1]
status_js = os.path.join(base, 'htdocs/luci-static/resources/view/homeproxy/status.js')
luci_hp = os.path.join(base, 'root/usr/share/rpcd/ucode/luci.homeproxy')
update_sh = os.path.join(base, 'root/etc/homeproxy/scripts/update_resources.sh')

def read(path):
    with open(path, encoding='utf-8') as f:
        return f.read()

def write(path, text):
    with open(path, 'w', encoding='utf-8', newline='') as f:
        f.write(text)

src = read(status_js)
if "{type:'dashboard',name:_('Dashboard')}" in src:
    src = src.replace(",{type:'dashboard',name:_('Dashboard')}", '', 1)
    if "{type:'dashboard'" in src:
        raise SystemExit('homeproxy: status.js dashboard row removal failed')
    write(status_js, src)
elif 'const resources=[' not in src or "{type:'dashboard'" in src:
    raise SystemExit('homeproxy: status.js dashboard resource anchor not found')
print('homeproxy: status.js resource table no longer lists Dashboard')

src = read(luci_hp)
if 'sing-box-dashboard' in src:
    old = ("\t},\n"
           "\tdashboard: {\n"
           "\t\tsource: 'https://codeload.github.com/SagerNet/sing-box-dashboard/zip/refs/heads/gh-pages',\n"
           "\t\tversion: `${HP_DIR}/dashboard/dashboard.ver`\n"
           "\t}\n"
           "};")
    if src.count(old) != 1:
        raise SystemExit('homeproxy: luci.homeproxy dashboard resource anchor not found')
    src = src.replace(old, "\t}\n};", 1)
    if 'sing-box-dashboard' in src:
        raise SystemExit('homeproxy: luci.homeproxy dashboard resource removal failed')
    write(luci_hp, src)
print('homeproxy: luci.homeproxy resources_get no longer exposes dashboard')

src = read(update_sh)
guarded = ("if [ ! -f \"$DASHBOARD_DIR/.metacubexd-custom\" ]; then\n"
           "\tupdate_resource dashboard \"$DASHBOARD_SOURCE\" \"$DASHBOARD_VERSION_URL\"\n"
           "fi")
direct = 'update_resource dashboard "$DASHBOARD_SOURCE" "$DASHBOARD_VERSION_URL"'
comment = '# dashboard 不再由 HomeProxy 资源管理更新（面板使用随固件打包的 MetaCubeXD）'
if guarded in src:
    src = src.replace(guarded, comment, 1)
elif direct in src:
    src = src.replace(direct, comment, 1)
elif comment not in src:
    raise SystemExit('homeproxy: update_resources.sh dashboard update anchor not found')
if '\nupdate_resource dashboard ' in src or '\tupdate_resource dashboard ' in src:
    raise SystemExit('homeproxy: update_resources.sh dashboard update removal failed')
write(update_sh, src)
print('homeproxy: update_resources.sh no longer updates the dashboard')
PY_HP_NO_DASHBOARD
