# OpenWrt 25.12.7 for Celeron 3215U（Broadwell-U 软路由）

基于 **OpenWrt 25.12.7 官方源码**（x86/64 Generic，apk 包管理器）的定制固件构建仓库，面向 **Intel Celeron 3215U** 软路由优化，由 GitHub Actions 云端从源码编译。

## 固件内容

| 组件 | 说明 |
| --- | --- |
| `luci-ssl` + `luci-i18n-base-zh-cn` | LuCI（HTTPS / mbedtls）+ 简体中文 |
| `luci-theme-maofan` `luci-app-maofan` `maofan-data` `maofan-stun` | 基于 [huladabang/luci-theme-maofan](https://github.com/huladabang/luci-theme-maofan) v1.3.6，**构建时直接采用私有 fork `Melieahs/luci-theme-maofan` 分支 `feat/sidebar-high-contrast`**（需仓库 Actions secret `MAOFAN_TOKEN` 才能检出私有 fork）。分支含两处定制：`bootstrap.css` 的 `a:focus { outline: thin dotted }` 改为 `a:focus-visible`（点击菜单不再残留虚线焦点框，键盘导航保留）；`cascade.css` 侧边栏当前分支父项（状态/系统等）使用与「主页」一致的高对比撞色选中态（浅色深底白字、深色近白底深字），子菜单当前项保持原设。首次启动即设为默认主题 |
| `nlbwmon` | maofan 仪表盘推荐，提供月度流量统计（未装时走 conntrack 回退） |
| `nikki` `luci-app-nikki` `mihomo-meta` `luci-i18n-nikki-zh-cn` | [nikkinikki-org/OpenWrt-nikki](https://github.com/nikkinikki-org/OpenWrt-nikki)（mihomo 透明代理），随固件编译而非预编译二进制；构建时下载 MetaCubeX `meta-rules-dat` 的 `geosite.dat` / `geoip.dat` 打进 `/etc/nikki/run/`（供 `geodata-mode: true` 的 GEOSITE/GEOIP 规则离线使用） |
| 网络/文件系统模块 | `kmod-tcp-bbr` `kmod-sched`(fq) `kmod-nft-offload` `kmod-usb-net-rtl8152` `kmod-fs-exfat` `kmod-fs-ntfs3`；x86/64 Generic 默认已含 `r8169` `e1000e` `igb` `ixgbe` `igc` `bnx2` `tg3` `i915` 等 |
| Docker | `docker` `dockerd` `containerd` `runc` `tini` `docker-compose` + `luci-app-dockerman`（中文，**本地定制**：侧边栏名改为「Docker」；概览页只保留精简信息表 + 4 个跟随主题明暗的统计卡片；原 Version/Environment 大表移到子菜单「信息」），默认数据目录 `/opt/docker/`；另含 `block-mount`（fstab 自动挂载大分区，如 `/dev/sda3` → `/opt/docker`）与 `fdisk`；首启脚本会清理构建系统生成的无效 `nikki` apk feed 行 |
| Tailscale | `tailscale` + `luci-app-tailscale-community`（中文）；首启脚本自动建 `network.tailscale` 接口、fw4 `tailscale` zone（accept + masq/masq6）、`lan→tailscale` 转发，并给 DHCP 客户端推送 `100.64.0.0/10 via 192.168.1.2` 路由，使局域网设备可直连 tailnet。新刷固件后需在 LuCI「服务 → Tailscale」登录一次（`/etc/tailscale/` 状态在 sysupgrade 时保留） |

版本固定：OpenWrt `v25.12.7`、nikki `2f47af550bc2562f103b4966f494e456b0e0b931`、maofan fork `feat/sidebar-high-contrast`（基于上游 v1.3.6 main；见 `.github/workflows/build.yml` 的 `env`）。

自建版本代号：`CONFIG_VERSION_CODE="Melieahs-3215u-1.0"`（见 `configs/3215u.config`），显示为 `OpenWrt 25.12.7 Melieahs-3215u-1.0`（`/etc/openwrt_release` 的 `DISTRIB_DESCRIPTION` 与 `/etc/openwrt_version`）；后续发版只改末尾数字（1.1、1.2…）。`VERSION_NUMBER` 保持 25.12.7 以保证 apk distfeeds 有效；`DISTRIB_REVISION`/os-release `BUILD_ID` 仍为上游 git 提交标识。

## 针对 Celeron 3215U 的优化

Celeron 3215U 是 **Broadwell-U 的削减版**（14nm，2 核 2 线程，1.7GHz 无睿频，2MB L3，15W，BGA-1168）。它虽然属于 Broadwell 一代，但指令集只到 **SSE4.1 / SSE4.2**（连同 SSE3 / SSSE3 / POPCNT，即 x86-64-v2 水平）：
**不支持 AVX、AVX2、FMA、BMI1/BMI2、AES-NI，也不支持 HWP（Speed Shift）/ Turbo Boost**（支持 VT-x、VT-d）。
（依据：Intel ARK 规格页仅列出 SSE4.1/SSE4.2；Wikipedia「List of Intel Celeron processors」Broadwell-U 一节列出的全系支持项为 MMX、SSE–SSE4.2、EIST、Intel 64、XD、VT-x、VT-d、Smart Cache。）

1. **编译器定向优化**：`CONFIG_TARGET_OPTIMIZATION="-O2 -pipe -march=x86-64-v2 -mtune=broadwell"`（OpenWrt 默认是 `-Os -pipe -funit-at-a-time`）。
   - `-march=x86-64-v2` 是 3215U 实际支持的最高 ISA 等级（SSE4.2 + POPCNT + CMPXCHG16B + LAHF/SAHF），musl 及所有目标侧 C/C++ 包都会按此生成代码；`-mtune=broadwell` 只调整调度/代价模型，**不会启用任何新指令**。
   - `-O2` 相对于默认的 `-Os` 是速度优先的取舍，代码体积和内存占用会略增；编译优化等级不等于网络性能提升，也不能保证在所有场景更快。如追求更小体积/内存，可把 `CONFIG_TARGET_OPTIMIZATION` 改回 `"-Os -pipe -march=x86-64-v2 -mtune=broadwell"`，并对比实际代理吞吐、CPU 占用、延迟和内存后再定。
   - > ⚠️ 切勿改成 `-march=broadwell` 或 `-march=haswell`：那会启用 AVX/AVX2/BMI/FMA/AES 等 3215U 没有的指令，固件可能在早期启动或运行中触发 Illegal Instruction（SIGILL）。不要使用 `-march=native`（在支持 AVX2 的构建机上编译同样会出问题）。
   - 由于 ISA 门槛是 x86-64-v2，固件也可运行在 2008 年后的 SSE4.2 级 x86-64 CPU 上（上机前仍建议确认具体 CPU 支持 SSE4.2）。
   - mihomo 等 Go 组件通过 `GOAMD64=v2`（要求与本机一致的 x86-64-v2 特性集，Go 默认是 v1）编译。
2. **BBR + fq 拥塞控制**（`kmod-tcp-bbr` + `kmod-sched`）：`net.core.default_qdisc=fq`、`net.ipv4.tcp_congestion_control=bbr`，代理大流量下丢包恢复与吞吐更好。
3. **防火墙软件流分载**（`kmod-nft-offload`）：首次启动自动打开 firewall4 的 `flow_offloading`（`flow_offloading_hw=0`）。普通 LAN↔WAN 转发流量可走软件 flow offloading 快速路径以节省 CPU；被 Nikki 接管的本机代理流量（TProxy/Redirect）通常不进入该转发快速路径，但是否完全兼容仍取决于 Nikki 的 nftables 规则、流量接管方式与防火墙规则优先级，应以实际规则和流量测试确认。如有异常可执行 `uci set firewall.@defaults[0].flow_offloading='0' && uci commit firewall && /etc/init.d/firewall restart` 关闭。
4. **RPS/RFS 双核分流（可调项，默认启用）**：3215U 只有 2 个低频物理核，常见单队列网卡（r8169/e1000e）的收包软中断默认只落在一个核上。`files/usr/libexec/3215u-rps.sh` 在启动时（`/etc/rc.local`）和网卡热插拔时（`/etc/hotplug.d/net/98-3215u-rps`）为物理网卡队列写入 `rps_cpus=3`、`rps_flow_cnt=4096`，配合 `net.core.rps_sock_flow_entries=32768`。这只是合理起点而非最优保证：RPS 会带来跨核中断与缓存开销，单队列网卡上未必有收益，建议实测对比「不启用 RPS / `rps_cpus=3` / 不同网卡队列配置」的吞吐、CPU 占用与延迟。临时关闭可对每个网卡队列执行 `echo 0 > /sys/class/net/<iface>/queues/rx-0/rps_cpus`（或删除 `/etc/hotplug.d/net/98-3215u-rps` 并去掉 `/etc/rc.local` 中的调用后重启）。
5. **网络栈参数**（`/etc/sysctl.d/99-3215u-net.conf`）：16MB socket 缓冲上限、`netdev_max_backlog=16384`、`somaxconn=4096`、客户端 TCP Fast Open、关闭空闲后慢启动、PMTU 探测。
6. **内核自带硬件能力**（x86/64 默认配置已开启，无需额外模块）：
   - `X86_INTEL_PSTATE=y`：Intel P-State 驱动，管理支持的 P-State 并通过 EIST 实现动态性能调节。3215U 不支持 HWP（Speed Shift），因此走的是非 HWP 模式（由内核驱动自行选择 P-State），不是硬件自主 P-State 控制。
   - `INTEL_IDLE=y`：Intel CPU 空闲状态驱动，负责 C-State 等待机状态管理（与 EIST 调频无关）。
   - `SENSORS_CORETEMP=y`（maofan 仪表盘读取 CPU 温度）、`CONFIG_HW_RANDOM_INTEL=y`、`SATA_AHCI` / `NVME` / `SDHCI_ACPI` 内置。
   - 说明：内核配置里的 `CONFIG_CRYPTO_AES_NI_INTEL=y` 等并不代表 3215U 能用 AES-NI——内核按 CPUID 在运行时选择实现，3215U 会自动走通用软件实现。

内核本身保持 OpenWrt 官方 6.12 配置（不加 `PREEMPT`/`HZ` 等侵入性改动；`TARGET_OPTIMIZATION` 也不作用于内核，内核按其默认 x86-64 基线编译），以稳定性优先。

## 分区与镜像

- rootfs 分区 **4096 MiB**（默认 104 MiB；1 GiB 对 Docker 等预置包偏小，故加大到 4 GiB），内核引导分区 32 MiB；其余空间留给 Docker 数据分区 `/dev/sda3`（见 Docker 行）。改分区大小需整盘重刷（不能 sysupgrade）。
- 产物（`bin/targets/x86/64/`，同时打包为 Actions artifact）：
  - `*squashfs-combined-efi.img.gz` / `*ext4-combined-efi.img.gz` — **UEFI 启动**（推荐先试这个）
  - `*squashfs-combined.img.gz` / `*ext4-combined.img.gz` — Legacy BIOS 启动
  - `*rootfs.tar.gz` — 仅根文件系统
  - `sha256sums`

## 构建

- **自动触发**：推送到 `main`（改动 `configs/`、`files/` 或 workflow）即编译；手动在 Actions 页 `workflow_dispatch`；推送 `v*` tag 会额外创建 GitHub Release 并附带固件。
- **耗时**：首次约 60–120 分钟（ubuntu-24.04 4 核 runner），`dl/` 与 ccache 有 Actions 缓存，后续增量更快。
- 失败时会上传 `build.log`、`config.diffconfig.txt`、`config.full.txt` 作为 artifact 便于排查。
- 构建末尾会自动运行 `scripts/check-isa.sh`：解包 `rootfs.tar.gz` 并用 `objdump` 反汇编全部用户态 ELF，确认不含 AVX/AVX2/FMA/BMI/AES-NI 等 3215U 不支持的指令（mihomo 为 Go 二进制，含运行期 CPUID 门控的 AVX2 例程，单独依靠 `GOAMD64=v2` 约束基线，不参与静态扫描）。检查不通过则构建失败、不会产出固件。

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
