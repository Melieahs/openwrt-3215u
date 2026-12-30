#!/bin/bash
# Runs on the cachyos build host (~/openwrt-3215u-build).
# Expects: build-config/ (this repo, synced), maofan-theme/packages/ (theme fork),
#          geodata/{geosite,geoip}.dat and an existing openwrt/ tree with feeds installed.
set -euo pipefail

export PATH="$HOME/.local/opt/owtools/usr/bin:$PATH"
export https_proxy=http://127.0.0.1:17897 http_proxy=http://127.0.0.1:17897
export no_proxy=localhost,127.0.0.1,192.168.0.0/16
# mihomo / docker (Go) target ISA: x86-64-v2, the highest level Celeron 3215U supports
export GOAMD64=v2

BASE="$HOME/openwrt-3215u-build"
cd "$BASE"

echo "== sync theme packages (fork branch) $(date)"
rm -rf openwrt/package/maofan
mkdir -p openwrt/package/maofan
cp -r maofan-theme/packages/. openwrt/package/maofan/
grep -n '^a:focus-visible' openwrt/package/maofan/luci-theme-maofan/htdocs/luci-static/maofan/bootstrap.css >/dev/null
grep -q 'mf-nav-active-bg' openwrt/package/maofan/luci-theme-maofan/htdocs/luci-static/maofan/cascade.css

echo "== sync custom files"
rm -rf openwrt/files
mkdir -p openwrt/files
cp -r build-config/files/. openwrt/files/
if [ -f geodata/geosite.dat ] && [ -f geodata/geoip.dat ]; then
	mkdir -p openwrt/files/etc/nikki/run
	cp -f geodata/geosite.dat geodata/geoip.dat openwrt/files/etc/nikki/run/
fi
chmod 0755 openwrt/files/etc/uci-defaults/* \
	openwrt/files/etc/rc.local \
	openwrt/files/etc/hotplug.d/net/* \
	openwrt/files/usr/libexec/3215u-rps.sh

echo "== apply dockerman overlay (Docker menu name, clean overview, Info page)"
DOCKERMAN_SRC=openwrt/feeds/luci/applications/luci-app-dockerman
if [ -d build-config/dockerman ] && [ -d "$DOCKERMAN_SRC" ]; then
	cp -r build-config/dockerman/. "$DOCKERMAN_SRC"/
	rm -rf openwrt/build_dir/target-*/luci-app-dockerman
fi

cd openwrt
echo "== configure"
cp ../build-config/configs/3215u.config .config
make defconfig > /tmp/defconfig-cachy.log 2>&1

missing=0
for sym in \
	CONFIG_TARGET_x86=y \
	CONFIG_TARGET_x86_64=y \
	CONFIG_TARGET_x86_64_DEVICE_generic=y \
	CONFIG_DEVEL=y \
	CONFIG_TARGET_OPTIONS=y \
	CONFIG_IMAGEOPT=y \
	CONFIG_VERSIONOPT=y \
	CONFIG_PACKAGE_luci-ssl=y \
	CONFIG_LUCI_LANG_zh_Hans=y \
	CONFIG_PACKAGE_luci-i18n-base-zh-cn=y \
	CONFIG_PACKAGE_luci-theme-maofan=y \
	CONFIG_PACKAGE_luci-app-maofan=y \
	CONFIG_PACKAGE_maofan-data=y \
	CONFIG_PACKAGE_maofan-stun=y \
	CONFIG_PACKAGE_nlbwmon=y \
	CONFIG_PACKAGE_luci-app-nikki=y \
	CONFIG_PACKAGE_nikki=y \
	CONFIG_PACKAGE_mihomo-meta=y \
	CONFIG_PACKAGE_luci-i18n-nikki-zh-cn=y \
	CONFIG_PACKAGE_kmod-tcp-bbr=y \
	CONFIG_PACKAGE_kmod-sched=y \
	CONFIG_PACKAGE_kmod-nft-offload=y \
	CONFIG_PACKAGE_kmod-usb-net-rtl8152=y \
	CONFIG_PACKAGE_kmod-fs-exfat=y \
	CONFIG_PACKAGE_kmod-fs-ntfs3=y \
	CONFIG_PACKAGE_luci-app-dockerman=y \
	CONFIG_PACKAGE_luci-i18n-dockerman-zh-cn=y \
	CONFIG_PACKAGE_dockerd=y \
	CONFIG_PACKAGE_docker=y \
	CONFIG_PACKAGE_docker-compose=y \
	CONFIG_PACKAGE_block-mount=y \
	CONFIG_PACKAGE_fdisk=y \
	CONFIG_PACKAGE_tailscale=y \
	CONFIG_PACKAGE_luci-app-tailscale-community=y \
	CONFIG_PACKAGE_luci-i18n-tailscale-community-zh-cn=y; do
	grep -qx "$sym" .config || { echo "MISSING CONFIG: $sym"; missing=1; }
done
grep -qxF 'CONFIG_TARGET_OPTIMIZATION="-O2 -pipe -march=x86-64-v2 -mtune=broadwell"' .config \
	|| { echo "MISSING TARGET_OPTIMIZATION"; missing=1; }
grep -qxF 'CONFIG_VERSION_CODE="Melieahs-3215u-1.0"' .config \
	|| { echo "MISSING VERSION_CODE"; missing=1; }
[ "$missing" = 0 ] || exit 1

echo "== download $(date)"
make download -j16 || make download -j1 V=s

echo "== build $(date)"
nice -n 5 make -j12 2>&1 | tee ../build.log

echo "== verify isa $(date)"
sh ../build-config/scripts/check-isa.sh bin/targets/x86/64/*-targz-rootfs.tar.gz 2>&1 | tee -a ../build.log

echo "== done $(date)"
ls -lh bin/targets/x86/64/*.img.gz bin/targets/x86/64/*rootfs.tar.gz bin/targets/x86/64/sha256sums
echo CACHY_BUILD_DONE
