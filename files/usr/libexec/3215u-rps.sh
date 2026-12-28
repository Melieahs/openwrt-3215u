#!/bin/sh
# Spread NIC RX softirq load across all CPU cores via RPS/RFS.
# Celeron 3215U: 2 physical cores (no SMT) with typically single-queue NICs
# (r8169 / e1000e); RPS lets the second core process receive packets in parallel.

cpus=$(grep -c '^processor' /proc/cpuinfo 2>/dev/null)
[ "${cpus:-1}" -gt 1 ] || exit 0
[ "$cpus" -gt 8 ] && cpus=8
# rps_cpus is a cpumask in hex: 2 cores -> "3", 4 cores -> "f"
mask=$(printf '%x' $(( (1 << cpus) - 1 )))
flow_cnt=4096

apply() {
	dev="$1"
	for q in /sys/class/net/"$dev"/queues/rx-*/rps_cpus; do
		[ -w "$q" ] || continue
		echo "$mask" > "$q" 2>/dev/null
		echo "$flow_cnt" > "${q%rps_cpus}rps_flow_cnt" 2>/dev/null
	done
}

if [ -n "$1" ]; then
	# hotplug path: only physical devices (have /device link), skip lo/bridges/veth/tun
	[ -e "/sys/class/net/$1/device" ] || exit 0
	apply "$1"
else
	# boot path: walk existing physical netdevs
	for d in /sys/class/net/*; do
		[ -e "$d/device" ] || continue
		apply "${d##*/}"
	done
fi
