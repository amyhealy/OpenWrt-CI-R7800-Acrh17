# OpenWrt-CI-r7800-acrh17

基于 GitHub Actions 的云编译项目：为 **Netgear R7800** 和 **ASUS RT-ACRH17** 出 ImmortalWrt 固件，**不含 Docker / 容器组件**（nodocker）。

源码：`https://github.com/immortalwrt/immortalwrt.git`，分支 `master`（内核 Linux 6.18，随上游更新）。

## 设备对照

| 设备 | target / subtarget | 配置符号 | 无线 |
| --- | --- | --- | --- |
| Netgear Nighthawk X4S R7800 | `ipq806x/generic` | `netgear_r7800` | QCA9984 ×2（2.4G/5G 各一路，ath10k-ct） |
| ASUS RT-ACRH17 | `ipq40xx/generic` | `asus_rt-ac42u` | QCA4019（2.4G）+ QCA9984（5G） |

ACRH17 在 OpenWrt 里的机型名是 `asus_rt-ac42u`（RT-ACRH17 / RT-AC42U / RT-AC2200 是同一块板子），固件文件名里出现 `asus_rt-ac42u` 是正常的。


## 自定义插件来源

所有启用的定制插件直接从 [amyhealy/packages](https://github.com/amyhealy/packages)（`main` 分支）获取，本项目不再保存插件源码副本或编译期字符串补丁：

- 构建时 `Scripts/Packages.sh` 克隆 `amyhealy/packages`，自动把顶层每个含 `Makefile` 的包目录复制到 `./package/<包名>`，并删除上游 feeds 里的同名包，避免重复定义。
- 当前包含：`luci-theme-argon`、`luci-app-argon-config`、`nlbwmon`、`luci-app-nlbwmon`、`luci-app-wifihistory`、`vnstat2`、`luci-app-vnstat2`。以后往 packages 仓库新增插件会自动编入，无需改动本项目。
- `Scripts/Packages.sh` 仍单独处理不在 packages 仓库里的外部源：DDNSTO（linkease）与 homeproxy + sing-box（VIKINGYFY/packages AI Edition）。
- `Scripts/Settings.sh` 只保留仓库外的构建调整：默认 IP/主机名、cpufreq 裁剪、ACRH17 镜像上限、服务菜单排序（homeproxy/wol/upnp/ddnsto）、状态页 DHCP 租约排序与「已连接站点」phy/ap 排序（`40_dhcp.js`、`60_wifi.js`、`wireless.js`），以及 HomeProxy 的 MetaCubeXD 面板与 Clash API 适配。

## Release 标签

Release 的 tag 为 `YYMMDD-排序位-HHMMSS-设备名`（如 `270101-2-100734-R7800`、`270101-1-095842-Acrh17`），按名称倒序展示即先按日期倒序；同一天内按排序位倒序排列设备：`AthenaNoDocker`(5) → `AthenaDocker`(4) → `ZNM2&360V6`(3) → `R7800`(2) → `Acrh17`(1)，同一设备再按时间倒序。

## 致谢

项目骨架来自 [amyhealy/OpenWRT-CI-nodocker](https://github.com/amyhealy/OpenWRT-CI-nodocker)，上游为 [VIKINGYFY/openwrt-ci](https://github.com/vikingyfy/openwrt-ci)，MIT 许可。

## HomeProxy + MetaCubeXD

HomeProxy 面板固定为 [MetaCubeXD](https://github.com/MetaCubeX/metacubexd) v1.281.1：`Scripts/Settings.sh` 在编译前把 `luci-app-homeproxy` 包内的 `/etc/homeproxy/dashboard` 换成 MetaCubeXD（官方 `compressed-dist.tgz`，校验 SHA256），并在 `generate_client.uc` 中启用 sing-box 原生 Clash REST API（`0.0.0.0:9090`，密钥复用 HomeProxy 的 Dashboard API 密钥），同时让 `update_resources.sh` 不再用 sing-box 官方面板覆盖，资源管理页只保留 `geoip`/`geosite` 规则集（不再显示或更新「仪表盘」条目）。刷机后可在 LuCI 的 HomeProxy → 客户端设置 → Dashboard 点「打开面板」访问 `http://<设备IP>:<dashboard_port>/dashboard/`。
