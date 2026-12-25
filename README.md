# OpenWrt-CI-r7800-acrh17

基于 GitHub Actions 的云编译项目：为 **Netgear R7800** 和 **ASUS RT-ACRH17** 出 ImmortalWrt 固件，**不含 Docker / 容器组件**（nodocker）。

源码：`https://github.com/immortalwrt/immortalwrt.git`，分支 `master`（内核 Linux 6.18，随上游更新）。

## 设备对照

| 设备 | target / subtarget | 配置符号 | 无线 |
| --- | --- | --- | --- |
| Netgear Nighthawk X4S R7800 | `ipq806x/generic` | `netgear_r7800` | QCA9984 ×2（2.4G/5G 各一路，ath10k-ct） |
| ASUS RT-ACRH17 | `ipq40xx/generic` | `asus_rt-ac42u` | QCA4019（2.4G）+ QCA9984（5G） |

ACRH17 在 OpenWrt 里的机型名是 `asus_rt-ac42u`（RT-ACRH17 / RT-AC42U / RT-AC2200 是同一块板子），固件文件名里出现 `asus_rt-ac42u` 是正常的。

## 致谢

项目骨架来自 [amyhealy/OpenWRT-CI-nodocker](https://github.com/amyhealy/OpenWRT-CI-nodocker)，上游为 [VIKINGYFY/openwrt-ci](https://github.com/vikingyfy/openwrt-ci)，MIT 许可。
