# OpenWrt-CI-r7800-acrh17

基于 GitHub Actions 的云编译项目：为 **Netgear R7800** 和 **ASUS RT-ACRH17** 出 ImmortalWrt 固件，**不含 Docker / 容器组件**（nodocker）。

源码：`https://github.com/immortalwrt/immortalwrt.git`，分支 `master`（内核 Linux 6.18，随上游更新）。

参考 [amyhealy/OpenWRT-CI-nodocker](https://github.com/amyhealy/OpenWRT-CI-nodocker) 的项目结构改写，把编译目标换成了 ipq806x / ipq40xx 这两台设备。

## 设备对照

| 设备 | target / subtarget | 配置符号 | 无线 |
| --- | --- | --- | --- |
| Netgear Nighthawk X4S R7800 | `ipq806x/generic` | `netgear_r7800` | QCA9984 ×2（2.4G/5G 各一路，ath10k-ct） |
| ASUS RT-ACRH17 | `ipq40xx/generic` | `asus_rt-ac42u` | QCA4019（2.4G）+ QCA9984（5G） |

ACRH17 在 OpenWrt 里的机型名是 `asus_rt-ac42u`（RT-ACRH17 / RT-AC42U / RT-AC2200 是同一块板子），固件文件名里出现 `asus_rt-ac42u` 是正常的。

## 目录说明

```
.github/workflows/   工作流：OpenWrt-CI（主）、WRT-CORE（公用核心）、WRT-TEST、Auto-Clean、Cache-Clean
.github/scripts/     宿主机构建环境准备（Go bootstrap、Python PGO）
Config/              编译配置：GENERAL.txt 公共部分，两台设备各一份
Scripts/             Settings.sh（改默认值）、Packages.sh（换包/锁版本）、Handles.sh（小修补）
files/               直接覆盖进固件的文件（nlbwmon 协议表、vnstat/nlbwmon 的 uci-defaults 修复）
```

## 使用方法

1. 把整个目录推到 GitHub 新仓库。**仓库名建议 `OpenWrt-CI-R7800-Acrh17`** —— GitHub 仓库名不允许出现 `/`，所以两台设备用 `-` 并列。
2. 仓库 `Settings → Actions → General → Workflow permissions` 选 **Read and write**（发 Release、清缓存需要）。
3. `Actions → OpenWrt-CI → Run workflow` 手动跑一次；或等每天的定时任务（北京时间 05:21，先由 Auto-Clean 清旧包再编译）。
4. 编完在 `Releases` 里下载。

首次编译（无缓存）大约 3~5 小时；有 ccache 缓存后通常 40~70 分钟。两台设备并行编译，互不影响。

## 常用自定义

- **改 IP**：编辑 `.github/workflows/OpenWrt-CI.yml` 里 `with:` 下的 `WRT_IP`（默认 `192.168.10.1`）。
- **改主机名**：改矩阵里每台设备的 `HOST` 字段——R7800 是 `r7800`，ACRH17 是 `Acrh17`。
- **无线**：用源码默认配置，不做任何注入（2.4G/5G 分别是 `ImmortalWrt` / `ImmortalWrt-5G`，默认未设密码即开放网络），首启后自己设。
- **加减插件**：改 `Config/GENERAL.txt`；只想临时试一个包，手动运行时在 `PACKAGE` 输入框里写 `CONFIG_PACKAGE_luci-app-xxx=y`（多行用换行分隔）。
- **换源码**：改 `OpenWrt-CI.yml` 的 `matrix.SOURCE` / `matrix.BRANCH`。默认 `immortalwrt/immortalwrt` 的 `master` 分支（内核 6.18，更新较快）；需要稳定分支可改回 `openwrt-25.12`（内核 6.12）。`WRT-TEST` 里可以直接试 `VIKINGYFY/immortalwrt` + `owrt`。
- **换主题**：改 `WRT_THEME`，`Scripts/Settings.sh` 会把 feeds collections 里的默认主题改成它。当前 `argon` 锁定为 [jerrykuku/luci-theme-argon](https://github.com/jerrykuku/luci-theme-argon) `v2.4.8` + [jerrykuku/luci-app-argon-config](https://github.com/jerrykuku/luci-app-argon-config) `v2.5.0-beta.1`，默认主题固定为 Argon，Vantage 相关包已显式关闭。

## 刷机提示

- **R7800**：原厂固件用 `Qualcommax-IPQ806X-R7800-squashfs-factory-owrt-*.img`（Web 后台直接刷）；已经是 OpenWrt 的用 `Qualcommax-IPQ806X-R7800-squashfs-sysupgrade-owrt-*.bin`。
- **ACRH17**：原厂固件不能直接刷 sysupgrade，要先用 `Qualcommax-IPQ40XX-Acrh17-initramfs-uImage-owrt-*.itb` 过渡（TFTP 救援模式上传），进系统后再刷 `Qualcommax-IPQ40XX-Acrh17-squashfs-sysupgrade-owrt-*.bin`。
- 默认地址 `192.168.10.1`，首次登录无密码，进后台自行设置。

## 几点说明

- 每天构建会先清理旧 Release，**固件 Release 保留最近 3 天**（按发布时间算，另至少保留最新 2 个兜底），工作流运行记录保留 3 天；缓存每周清一次，构建后自动滚动删除旧代缓存（GitHub 缓存配额 10G）。
- **内核 6.18 随上游更新**：两台设备的构建源码分支为 `immortalwrt/immortalwrt` `master`，其 target 内核为 Linux 6.18（`target/linux/generic/kernel-6.18`，ipq806x / ipq40xx 的 `KERNEL_PATCHVER:=6.18`；当前上游为 6.18.68）。不再锁定版本号/tarball SHA256，也不再覆盖内核补丁（原 `patches/` 下的 6.12 b53 补丁和 6.12.123 专用的 stmmac 302 删除逻辑已移除）；`Scripts/Settings.sh` 只打印当前上游内核版本，上游升级后无需改动。
- 打包时保留 sysupgrade / factory / initramfs 三类镜像，统一命名 `Qualcommax-<IPQ806X|IPQ40XX>-<设备>-<镜像类型>-owrt-<日期-时间>.<后缀>`：
  - R7800：`Qualcommax-IPQ806X-R7800-squashfs-sysupgrade-owrt-26.12.17-14.55.00.bin`、`...-squashfs-factory-owrt-...img`、`...-initramfs-uImage-owrt-...`（无后缀）；
  - ACRH17：`Qualcommax-IPQ40XX-Acrh17-squashfs-sysupgrade-owrt-...bin`、`...-initramfs-uImage-owrt-...itb`（无 factory）；
  - 同目录的配置、包清单、插件包、Release 标签同步使用 `Qualcommax-IPQ806X-R7800-owrt-*` / `Qualcommax-IPQ40XX-Acrh17-owrt-*` 前缀（日期时间取自编译开始时刻）。
- 默认没有开启 flow offloading。硬件/软件加速会让 `nlbwmon`、`vnstat` 的逐 IP 实时速率失真，需要准确统计就先别开。
- **主题 Argon 锁定 2.4.8 + 设置页 v2.5.0-beta.1**：`Scripts/Packages.sh` 会删掉 feeds 自带的 3.x 主题，改为克隆 [jerrykuku/luci-theme-argon](https://github.com/jerrykuku/luci-theme-argon) 的 `v2.4.8` 到 `package/luci-theme-argon`，并克隆 [jerrykuku/luci-app-argon-config](https://github.com/jerrykuku/luci-app-argon-config) 的 `v2.5.0-beta.1` 到 `package/luci-app-argon-config`（v2 主题本体不带设置页和 `/etc/config/argon`，必须成对使用）。`Config/GENERAL.txt` 同时启用 `luci-theme-argon=y` 与 `luci-app-argon-config=y`；`Scripts/Handles.sh` 的配色补丁改到 `package/luci-app-argon-config/root/etc/config/argon`（主色 `#31a1a1`、透明度 0.5、壁纸 bing、模式 normal）。默认主题固定为 Argon：`Scripts/Settings.sh` 把 collections 默认依赖从 bootstrap 换成 argon，`files/etc/uci-defaults/99-argon-default-theme` 与主题自带 `30_luci-theme-argon` 首启写入 `luci.main.mediaurlbase=/luci-static/argon`。Vantage（`luci-theme-vantage` / `luci-app-vantage*`）已在配置里显式关闭，CI 在 defconfig 后断言 Argon 两包为 `y` 且 Vantage 未启用。
- **内置 coremark 跑分**：`Config/GENERAL.txt` 里加了 `CONFIG_PACKAGE_coremark=y`（feeds/packages `utils/coremark`，默认 `-O3` + 多线程 16 线程，跟随包默认配置）。装上后 `/bin/coremark` 可手动跑；包自带的 uci-defaults 和 postinst 会往 `/etc/crontabs/root` 写一条 `0 4 * * * /etc/coremark.sh`，每天 04:00 把结果写到 `/etc/bench.log`（`CoreMark 1.0` 分数），首次启动也会跑一次。不想让它定时跑就删掉 root 的 crontab 里那条。
- **homeproxy 用的是 [VIKINGYFY/packages](https://github.com/VIKINGYFY/packages) 的 AI Edition 版**（`luci-app-homeproxy 20261207` + `sing-box 1.15.0-beta.1`），不是 feeds 里那份。原因：feeds 的前端只配 `sing-box 1.12.x`，而这份按 1.15 的接口写（`LUCI_EXTRA_DEPENDS` 要求 `sing-box >= 1.15.0_alpha16-r2`，转发走 `kmod-nft-queue` + 内核侧 native tools，还自带 `120-add-homeproxy-native-tools.patch`）。`Scripts/Packages.sh` 会把 `feeds/luci/applications/luci-app-homeproxy` 与 `feeds/packages/net/sing-box` 一起删掉再拷进来，**前端与内核必须成对**，CI 在 defconfig 后断言两者都是 `=y`。另外这份 Makefile 里写了 `+flock`，但 25.12 的 feeds 没有名为 `flock` 的包（脚本里的 `flock -n 9` 由 busybox 的 FLOCK applet 提供，默认开启），构建时按需摘掉这条依赖，否则镜像装配阶段会报 `cannot install package luci-app-homeproxy`。Dashboard 资源约 8 MiB，已计入 ACRH17 放开后的 124 MiB 上限。
- **ACRH17 的镜像上限已被放开**：`ipq40xx/image/generic.mk` 里 `IMAGE_SIZE := 20439364`（19.49 MiB）是 ASUS 原厂 Web 升级页的上限，不是闪存容量；该机 DTS 的 ubi 分区是 124 MiB，sysupgrade 写的就是这个卷。`Scripts/Settings.sh` 构建时改成 `130023424`，否则 samba4 / homeproxy 这套插件根本装不下（check-size 会直接删镜像）。代价：镜像不能再从 ASUS 原厂 Web 页面刷，必须走 initramfs → sysupgrade。
- **nlbwmon 只统计 DHCP 静态租约里的终端**：`Scripts/Settings.sh` 在构建时改写 `luci-app-nlbwmon` 的 `display.js`，在 `query()` 这个共用取数入口按 `/etc/config/dhcp` 的 `config host` 过滤（主机表 / 协议表 / IPv6 表 / 明细弹窗同一口径），并隐藏 MAC 全零的「其他」行。一条静态租约都没配时不过滤，并在页面提示一次（`No DHCP static lease configured, listing every host.`）。
- **同一台设备多块网卡也能看到 IPv6**：租约里通常只登记了当次 DHCP 请求的那个 MAC，另一块网卡的 IPv6 流量记在别的 MAC 名下会整段消失。过滤时把 `record(ip,mac)` 与 LuCI host hints 当成二部图，从租约 IP/MAC 做连通扩散，同一设备的多个 MAC、同一 IP 的多个 MAC 都保留。同时给 `luci-app-nlbwmon` 的 ACL 补了 `uci: dhcp` 读权限（原 ACL 只有 `nlbwmon`，非 root 会话读不到租约就等于不过滤），uci 读不到时退回直接解析 `/etc/config/dhcp`。明细弹窗的锚点 `href` 用数据库原值（小写 MAC / 无 MAC 时用 IP），主机名再补一层 rDNS 反查。
- **饼图换成 Okabe-Ito 配色**：`display.js` 原先按 `hsl(0..120°, 80%, 50%)` 动态生成彩虹色，条目一多邻近扇区颜色接近。`Scripts/Settings.sh` 的补丁改成固定 7 色色盲友好调色板循环使用：`#e69f00` 橙、`#56b4e9` 天蓝、`#009e73` 青绿、`#f0e442` 黄、`#0072b2` 蓝、`#d55e00` 朱红、`#cc79a7` 粉（按扇区从大到小依次取色，超过 7 个循环）；tooltip 悬停行底色改为同色系浅色（`label[2]` 存浅色值，不再拼 `hsl()`）。IPv6 页面里写死的 `hsl(140/180/50,100%,50%)` 也映射到同一套调色板（IPv4/纯 IPv4 → 青绿，IPv6/纯 IPv6 → 天蓝，双栈 → 黄）。无流量占位仍为 `#cccccc`。
- **nlbwmon 卡住、连接数和流量不再变化**：这个 target 内核的 `net.core.rmem_max` 默认只有 180224，nlbwmon 请求的 netlink 接收缓冲（默认 512 KiB，手动调到了 1 MiB）会被内核截到 176 KiB。conntrack 表一大，周期性 dump 时 `recvmsg` 报 `ENOBUFS`，日志出现 `Netlink receive failure: Out of memory` / `Unable to dump conntrack: No buffer space available`，字节和连接数停在上次成功刷新的快照。修复是 `files/etc/uci-defaults/99-nlbwmon-rmem`：开机时把 `/etc/sysctl.conf` 里的 `net.core.rmem_max` 提到 4194304 并立即写 `/proc`（`/etc/sysctl.conf` 在 sysupgrade 保留清单里，直接放新文件会被旧文件盖掉，所以用 uci-defaults 追加）。
- **vnstat 重启后凭空多出几 GB 流量**：vnstatd 2.13（`vnstat2` 包）把上次的接口原始计数器存在 `/etc/config/userdata/vnstat/vnstat.db`。重启后新计数器比旧值小，默认 `64bitInterfaceCounters -2`（自动探测）在旧值和新值都小于 4 GiB 时按 32 位回卷算：`2³² - old + new`。日志里是 `Traffic rate for "..." higher than set maximum ... (64bit:0), syncing.`；1 Gbps 接口的保护阈值约 `1000 Mbit × 41s × 1.02 ≈ 5.49 GB`，回卷出来的几 GB 没超过阈值就被当成真实流量写进跨重启的 5 分钟桶（这次 `lan3`、`phy0-ap0` 中招，`wan`/`lan4`/`lan2` 因累计值超 4 GiB 或限速 100 Mbit 被 `syncing` 丢掉）。修复是 `files/etc/uci-defaults/99-vnstat-counters`：开机时把 `/etc/vnstat.conf` 改成 `64bitInterfaceCounters 1`（负差值按 64 位算必然超速被丢弃），并给 `/etc/init.d/vnstat` 的 `vnstatd` 启动命令加 `--sync`（启动后第一次采样只同步计数器基准、不记流量）。用 uci-defaults 是因为 `/etc/vnstat.conf` 是包 conffile、`/etc/init.d/vnstat` 也在 sysupgrade 保留范围内，直接放 `files/` 可能被旧文件盖掉；脚本幂等，每次刷机首启在 S10boot（早于 vnstat 的 `START=60`）生效。它只防以后，已经写进数据库的错误桶不会自动消失，介意的话停掉 vnstat 删掉 `vnstat.db` 重新开始。
- **插件包压缩包（`plugins-*.zip`）**：每次编译完成后 `WRT-CORE.yml` 的 `Package Plugins` 步骤会调用 `Scripts/pack-plugins.py`，从 `bin/packages` / `bin/targets` 里挑出点名的 luci 插件及其在固件里缺的依赖，**全部平铺在 `packages/` 下，不再按 `<架构>/<feed>` 分目录**，再压成 `plugins-Qualcommax-<IPQ806X|IPQ40XX>-<设备>-owrt-<时间>.zip`（没有 zip 时退回 `.tar.gz`）随 Release 一起发布；包里附 `README.txt`，解压后 `apk add --allow-untrusted ./packages/*.apk`（老 opkg 固件用 `opkg install ./packages/*.ipk`）。点名清单在 `WRT-CORE.yml`：`athena-led / autoreboot / cifs-mount / ddns-go / ddnsto / homeproxy / honk / nlbwmon / openclash / openlist / qbittorrent / qca-ppe-qos / samba4 / upnp / usb-printer / vlmcsd / vnstat2 / vsftpd / wifihistory / wol / zerotier / luci-app-argon-config / luci-theme-argon`（Argon 主题 2.4.8 与设置页 v2.5.0-beta.1 分别来自 jerrykuku 两个仓库）。其中 `luci-app-athena-led`（京东云 AX6600 灯控）、`luci-app-honk`（需内核 BTF/eBPF 的透明代理）、`luci-app-qca-ppe-qos`（高通 PPE/NSS 专用）在本仓库的 25.12 源码 / ipq806x / ipq40xx 目标上不存在或不适用，打包时会打印 `requested but not built` 并跳过，不影响固件与其余插件包。`luci-app-ddns-go`、`luci-app-openclash`、`luci-app-vlmcsd`、`luci-app-openlist`、`luci-app-qbittorrent` 在 `Config/GENERAL.txt` 里写成 `=m`：**只编成插件包，不写进固件**（照旧保持这些插件不占固件体积）。
- **服务菜单顺序**：`Scripts/Settings.sh` 在构建时把「服务」里的 `HomeProxy → 宽带监控(nlbwmon) → 流量监控器(vnstat2) → 网络唤醒(wol) → UPnP IGD & PCP → DDNSTO 远程控制 → WIFI客户端历史记录(wifihistory)` 七个入口的 LuCI `order` 固定为 10–16（ddnsto 为旧式 Lua controller，改 `entry()` 的 order 参数）；其中 `vnstat2` 与 `wifihistory` 原挂在「状态(admin/status)」菜单下，构建时把 `menu.d` 的菜单 key 整体搬到 `admin/services` 下，其余服务顺延。`luci-app-wifischedule` 已从固件配置和插件包清单中移除。
- **LuCI 版本号保持源码原样**：不再往状态页版本字符串末尾追加 `<仓库所有者>-<编译时间>`（以前会显示成 `... / amyhealy-26.12.14-15.00.51`），要核对构建看 Release 标签和固件文件名。
- **状态页 DHCP 租约按 IPv4 排序**：`Scripts/Settings.sh` 在构建时改写 `luci-mod-status` 的 `40_dhcp.js`，主界面「DHCP 租约」里的「已分配的 DHCPv4 租约」按 IPv4 地址数值升序显示（`192.168.10.2` 排在 `192.168.10.10` 之前，不是字符串顺序），地址缺失/非法的租约排在最后；只影响状态概览页，不改「网络 → DHCP/DNS」设置页的租约表。
- **cpufreq**：只关掉 LuCI 的「CPU 频率调节」页面。`luci-app-cpufreq` 是 ImmortalWrt target `DEFAULT_PACKAGES` 默认带的（ipq806x / ipq40xx 都是），只在 `.config` 里写 `=n` 会被 defconfig 改回 `=m`，还会把 `cpufreq` 本体一起降级成 `m`（固件里就查不到了）。`Scripts/Settings.sh` 改为直接从两个 target 的 `Makefile` 里删掉这个词，再显式 `CONFIG_PACKAGE_cpufreq=y`；CI 断言前端不为 `y/m`、`cpufreq` 必须为 `y`。内核调频驱动/调速器照旧。
- **nlbwmon 协议名表已扩充**：`files/usr/share/nlbwmon/protocols` 覆盖包内同名文件。注意 `Scripts/Settings.sh` 必须把 `files/` 拷到构建树的 `./files/`（`include/image.mk` 里 `prepare_rootfs` 只合并这个目录，且时机在包安装之后，能盖掉包内同名文件）；拷到构建树根 `./usr/...` 不会进固件，以前就是这个问题，已修正。原表 46 条，现 105 条（合并本仓库与 athena 项目补充的条目去重后共 59 条），格式固定为 `<l4proto> <port> <名称，≤32 字节>`，**不能写注释行**——`protocol.c` 里用 `fscanf("%hhu %hu %32[^\n]")` 逐行读，遇到非数字行会直接停止解析，后面的条目全部失效。本仓库侧要点：`17 123 NTP`（原来只登记了 TCP 123，而 NTP 实际走 UDP 123）、`17 853` 由 DNS-over-TLS 更正为 DNS-over-QUIC，并补 QUIC/HTTP-alt/SMTPS/Submission/OpenVPN/WireGuard/ISAKMP/NAT-T/L2TP/PPTP/STUN/MQTT/RTMP/Rsync/NFS/VNC/Redis/MySQL/PostgreSQL/MongoDB/BitTorrent/Transmission/Plex/Jellyfin/Spotify/Clash/Shadowsocks/SSDP/WS-Discovery/Home Assistant 等；从 athena 合并进来的是 RTSP、IPP、LDAPS、KMS、Synology-DSM、SIP/SIP-TLS、WSD、IRC/IRC-TLS、Git、Syncthing、Minecraft/Minecraft-Bedrock、Steam、STUN/TURN-TLS 等（同名冲突处保留本仓库已修正的命名，athena 里 `17 853` 仍写成 DNS-over-TLS 是错的）。上游若后续改了这份表，需要手动同步——历史流量库里协议索引会随名称顺序变化，升级后旧记录可能对不上名字。
- ACRH17 的 SMB 现在用 `luci-app-samba4`（原来因为 19.49 MiB 上限才退到 ksmbd，上限放开后不再需要）。
- `Config/PRIVATE.txt`、`Scripts/PRIVATE.sh` 为个人私有配置预留（不提交也能正常构建）。

## 致谢

项目骨架来自 [amyhealy/OpenWRT-CI-nodocker](https://github.com/amyhealy/OpenWRT-CI-nodocker)，上游为 [VIKINGYFY/openwrt-ci](https://github.com/vikingyfy/openwrt-ci)，MIT 许可。
