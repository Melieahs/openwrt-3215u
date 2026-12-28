# OpenWrt 25.12.7 for Celeron 3215U（Broadwell-U 软路由）

基于 **OpenWrt 25.12.7 官方源码**（x86/64 Generic，apk 包管理器）的定制固件构建仓库，面向 **Intel Celeron 3215U** 软路由优化，由 GitHub Actions 云端从源码编译。

## 固件内容

| 组件 | 说明 |
| --- | --- |
| `luci-ssl` + `luci-i18n-base-zh-cn` | LuCI（HTTPS / mbedtls）+ 简体中文 |
| `luci-theme-maofan` `luci-app-maofan` `maofan-data` `maofan-stun` | [huladabang/luci-theme-maofan](https://github.com/huladabang/luci-theme-maofan) v1.3.4 主题与家庭网络仪表盘，**首次启动即设为默认主题** |
| `nlbwmon` | maofan 仪表盘推荐，提供月度流量统计（未装时走 conntrack 回退） |
| `nikki` `luci-app-nikki` `mihomo-meta` `luci-i18n-nikki-zh-cn` | [nikkinikki-org/OpenWrt-nikki](https://github.com/nikkinikki-org/OpenWrt-nikki)（mihomo 透明代理），随固件编译而非预编译二进制 |
| 网络/文件系统模块 | `kmod-tcp-bbr` `kmod-sched`(fq) `kmod-nft-offload` `kmod-usb-net-rtl8152` `kmod-fs-exfat` `kmod-fs-ntfs3`；x86/64 Generic 默认已含 `r8169` `e1000e` `igb` `ixgbe` `igc` `bnx2` `tg3` `i915` 等 |

版本固定：OpenWrt `v25.12.7`、nikki `2f47af550bc2562f103b4966f494e456b0e0b931`、maofan `v1.3.4`（见 `.github/workflows/build.yml` 的 `env`）。

## 针对 Celeron 3215U 的优化

Celeron 3215U 是 Broadwell-U（第 5 代，14nm，2 核 2 线程，1.7GHz，15W，支持 x86-64-v3 / AES-NI / VT-x / HWP）。

1. **编译器定向优化**：`CONFIG_TARGET_OPTIMIZATION="-O2 -pipe -march=broadwell"`（默认是 `-Os -pipe`）。musl 与全部目标侧 C/C++ 包启用 AVX2 / BMI1+2 / FMA / MOVBE / LZCNT，对压缩、TLS、DNS、nftables 等有实际收益；x86 磁盘充足，用 `-O2` 换速度而非 `-Os` 省体积。
   > ⚠️ 固件只能在 **Broadwell（2014 年，第 5 代 Core）及更新的 Intel CPU** 上启动，不能用于更老的 CPU 或部分虚拟机默认 CPU 型号。
2. **BBR + fq 拥塞控制**（`kmod-tcp-bbr` + `kmod-sched`）：`net.core.default_qdisc=fq`、`net.ipv4.tcp_congestion_control=bbr`，代理大流量下丢包恢复与吞吐更好。
3. **防火墙软件流分载**（`kmod-nft-offload`）：首次启动自动打开 firewall4 的 `flow_offloading`（`flow_offloading_hw=0`）。直连的 LAN↔WAN 转发走 fast path，CPU 留给 Nikki/mihomo；被 Nikki 在 prerouting 接管的代理流量不受影响。
4. **RPS/RFS 双核分流**：3215U 只有 2 个物理核，常见单队列网卡（r8169/e1000e）的收包软中断只落在一个核上。`files/usr/libexec/3215u-rps.sh` 在启动时（`/etc/rc.local`）和网卡热插拔时（`/etc/hotplug.d/net/98-3215u-rps`）为物理网卡队列写入 `rps_cpus=3`、`rps_flow_cnt=4096`，配合 `net.core.rps_sock_flow_entries=32768`。
5. **网络栈参数**（`/etc/sysctl.d/99-3215u-net.conf`）：16MB socket 缓冲上限、`netdev_max_backlog=16384`、`somaxconn=4096`、客户端 TCP Fast Open、关闭空闲后慢启动、PMTU 探测。
6. **内核自带硬件能力**（x86/64 默认配置已开启，无需额外模块）：`CONFIG_CRYPTO_AES_NI_INTEL=y`（AES-NI）、`X86_INTEL_PSTATE=y` + `INTEL_IDLE=y`（HWP 动态调频，默认策略兼顾省电与响应）、`CONFIG_HW_RANDOM_INTEL=y`、`SENSORS_CORETEMP=y`（maofan 仪表盘读取 CPU 温度）、`SATA_AHCI` / `NVME` / `SDHCI_ACPI` 内置。

内核本身保持 OpenWrt 官方 6.12 配置（不加 `PREEMPT`/`HZ` 等侵入性改动），以稳定性优先。

## 分区与镜像

- rootfs 分区 **1024 MiB**（默认 104 MiB），内核引导分区 32 MiB，后续装插件空间充足。
- 产物（`bin/targets/x86/64/`，同时打包为 Actions artifact）：
  - `*squashfs-combined-efi.img.gz` / `*ext4-combined-efi.img.gz` — **UEFI 启动**（推荐先试这个）
  - `*squashfs-combined.img.gz` / `*ext4-combined.img.gz` — Legacy BIOS 启动
  - `*rootfs.tar.gz` — 仅根文件系统
  - `sha256sums`

## 构建

- **自动触发**：推送到 `main`（改动 `configs/`、`files/` 或 workflow）即编译；手动在 Actions 页 `workflow_dispatch`；推送 `v*` tag 会额外创建 GitHub Release 并附带固件。
- **耗时**：首次约 60–120 分钟（ubuntu-24.04 4 核 runner），`dl/` 与 ccache 有 Actions 缓存，后续增量更快。
- 失败时会上传 `build.log`、`.config`、`config.diffconfig.txt` 作为 artifact 便于排查。

### 修改配置

- 增删包 / 改参数：编辑 `configs/3215u.config`（seed 形式，`make defconfig` 会自动补全默认值）。
- 首次启动默认值、sysctl、热插拔脚本：编辑 `files/`（会原样覆盖进 OpenWrt 根目录）。
- 升级上游版本：改 `.github/workflows/build.yml` 顶部的 `OPENWRT_VERSION`、`NIKKI_COMMIT`、`MAOFAN_TAG`。

## 刷写与首次使用

```bash
# 示例：写到 /dev/sdX（整盘，会清空数据）；也可用 balenaEtcher / Rufus 写 .img.gz 解压后的 .img
gunzip openwrt-25.12.7-x86-64-generic-squashfs-combined-efi.img.gz
sudo dd if=openwrt-25.12.7-x86-64-generic-squashfs-combined-efi.img of=/dev/sdX bs=4M conv=fsync status=progress
```

- 默认 LAN 为 `br-lan`（静态地址 **`192.168.1.2`**，由 `files/etc/uci-defaults/96-3215u-default-ip` 在首次启动写入），首次登录 `http://192.168.1.2`，用户名 `root`、**密码为空** —— 登录后请立即在「系统 → 管理权」设置密码。
- 首启后默认主题应为 MaoFan；若仍显示 Bootstrap，执行 `uci set luci.main.mediaurlbase='/luci-static/maofan' && uci commit luci && /etc/init.d/rpcd restart`。
- 验证优化项：`sysctl net.ipv4.tcp_congestion_control net.core.default_qdisc net.core.rps_sock_flow_entries`、`cat /sys/class/net/eth0/queues/rx-0/rps_cpus`、`uci show firewall.@defaults[0] | grep flow`。
- Nikki 首次使用需在「服务 → Nikki」导入订阅/配置后启用；mihomo 本体位于 `/usr/libexec/mihomo`（`/usr/bin/mihomo` 为其链接）。

## 未包含（可按需追加）

Intel Wi-Fi（`kmod-iwlwifi` + 固件）、Docker、zram-swap、ttyd 等均未选择；在 `configs/3215u.config` 里加上对应 `CONFIG_PACKAGE_*=y` 后重新触发构建即可。
