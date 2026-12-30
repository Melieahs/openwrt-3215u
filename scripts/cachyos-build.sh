#!/bin/bash
# Quick iteration build on cachyos (192.168.1.5, 16 cores / 32 GB) instead of GitHub Actions.
# Run from anywhere: bash scripts/cachyos-build.sh
#
# Requires an SSH reverse tunnel that exposes the Mac's proxy (127.0.0.1:7897) on
# cachyos as 127.0.0.1:17897 (cachyos has no direct internet):
#   ssh -N -R 17897:127.0.0.1:7897 cyu@192.168.1.5 &
set -euo pipefail

REPO_DIR="$(cd "$(dirname "$0")/.." && pwd)"
THEME_DIR="${THEME_DIR:-$REPO_DIR/../luci-theme-maofan}"
CACHY="${CACHY:-cyu@192.168.1.5}"
BASE="${CACHY_BASE:-/home/cyu/openwrt-3215u-build}"
GEODATA_DIR="${GEODATA_DIR:-/tmp/ow-geodata}"
SSH_OPTS=(-o BatchMode=yes -o ConnectTimeout=8)

echo "== check cachyos + proxy tunnel"
if ! ssh "${SSH_OPTS[@]}" "$CACHY" 'bash -lc "curl -sS -m 8 -o /dev/null -x http://127.0.0.1:17897 https://github.com"' 2>/dev/null; then
	echo "proxy tunnel not working; start it first:" >&2
	echo "  ssh -N -R 17897:127.0.0.1:7897 $CACHY &" >&2
	exit 1
fi

mkdir -p "$GEODATA_DIR"
for f in geosite.dat geoip.dat; do
	if [ ! -s "$GEODATA_DIR/$f" ]; then
		echo "== fetching $f"
		https_proxy=http://127.0.0.1:7897 http_proxy=http://127.0.0.1:7897 \
			curl -fsSL --retry 3 -o "$GEODATA_DIR/$f" \
			"https://github.com/MetaCubeX/meta-rules-dat/releases/download/latest/$f"
	fi
done

echo "== sync build repo / theme fork / geodata"
ssh "${SSH_OPTS[@]}" "$CACHY" "mkdir -p '$BASE/build-config' '$BASE/maofan-theme/packages' '$BASE/geodata'"
rsync -az --delete --exclude .git --exclude artifacts --exclude preview \
	"$REPO_DIR/" "$CACHY:$BASE/build-config/"
rsync -az --delete --exclude .git "$THEME_DIR/packages/" "$CACHY:$BASE/maofan-theme/packages/"
rsync -az "$GEODATA_DIR/" "$CACHY:$BASE/geodata/"

echo "== remote configure + build (log: ~/ow-iterate.log on cachyos)"
ssh "${SSH_OPTS[@]}" "$CACHY" \
	"cd '$BASE' && setsid bash build-config/scripts/cachyos-remote.sh </dev/null > '$BASE/ow-iterate.log' 2>&1 & echo started"
echo "follow with: ssh $CACHY 'tail -f ~/ow-iterate.log'"
