#!/bin/sh
# Static ISA guard for Celeron 3215U.
#
# The 3215U is a cut-down Broadwell-U: it only supports SSE4.1/SSE4.2 + POPCNT
# (x86-64-v2 level). AVX/AVX2/FMA/BMI/AES-NI/PCLMUL/RDRAND/MOVBE would raise
# SIGILL on it, so every userland ELF binary in the rootfs must stay within
# x86-64-v2. This script disassembles them with objdump and fails on any
# forbidden instruction.
#
# Usage: check-isa.sh <rootfs.tar.gz>
set -u

TARBALL="${1:?usage: check-isa.sh <rootfs.tar.gz>}"
TAB=$(printf '\t')

TMP="$(mktemp -d)"
trap 'rm -rf "$TMP"' EXIT
tar -xzf "$TARBALL" -C "$TMP"

# Forbidden instructions (mnemonic column is preceded by a TAB in objdump output):
#  - registers only present with AVX/AVX2/AVX-512: %ymm, %zmm
#  - VEX/EVEX-encoded mnemonics (v-prefixed AVX family, incl. FMA/AVX2)
#  - AES-NI / PCLMUL / BMI1 / BMI2 / LZCNT / TZCNT / MOVBE / RDRAND / RDSEED / ADX
# POPCNT and SSE4.x are allowed (x86-64-v2) and are deliberately not matched.
REGEX='%ymm|%zmm'
REGEX="$REGEX|${TAB}v(mov|add|sub|mul|div|sqrt|max|min|and|andn|or|xor|test|p|fm|fnm|zeroupper|zeroall|broadcast|insert|extract|perm|pack|punpck|pshuf|psll|psrl|psra|cvtsi|cvttsi|cvtdq2|cvtps2|cvtpd2|cvttss2|cvttsd2|cvtss2|cvtsd2|comis|ucomis|cmp|shuf|maskmov|pmov|gather|scatter|rcp|rsqrt|lddqu|movntdq|hadd|hsub|addsub|dp|round|getexp|getmant|fixupimm|range|reduce|scalef|conflict|prol|ptest|pternlog|pexpand|pcompress|pshld|pshrd|mpsadbw)[a-z0-9]*\b"
REGEX="$REGEX|${TAB}(aes(enc|enclast|dec|declast|imc|keygenassist)|pclmul[a-z0-9]*|andn|bextr|blsi|blsmsk|blsr|bzhi|mulx|pdep|pext|rorx|sarx|shlx|shrx|lzcnt|tzcnt|movbe|rdrand|rdseed|adcx|adox)\b"

scan_file() {
	f="$1"
	hits=$(objdump -d --no-show-raw-insn "$f" 2>/dev/null | grep -E -m 3 "$REGEX" || true)
	if [ -n "$hits" ]; then
		echo "FAIL: $f"
		printf '%s\n' "$hits" | sed 's/^/    /'
		return 1
	fi
	return 0
}

failed=0
checked=0
go_skipped=0
for f in $(find "$TMP" -type f \
	\( -path "$TMP/bin/*" -o -path "$TMP/sbin/*" -o -path "$TMP/usr/bin/*" \
	   -o -path "$TMP/usr/sbin/*" -o -path "$TMP/lib/*" -o -path "$TMP/usr/lib/*" \
	   -o -path "$TMP/usr/libexec/*" \) \
	! -path "*/modules/*" ! -name '*.ko' ! -name '*.bin' 2>/dev/null | sort); do
	ft=$(file -b "$f" 2>/dev/null || true)
	case "$ft" in
		ELF*) ;;
		*) continue ;;
	esac
	# Go binaries (mihomo, yq, ...): the Go runtime/asm contains CPUID-gated
	# AVX2 routines that never execute on a non-AVX2 CPU. Their compile-time
	# baseline is enforced by GOAMD64=v2 instead, so skip static scanning.
	case "$ft" in
		*"Go BuildID"*) go_skipped=$((go_skipped + 1)); continue ;;
	esac
	checked=$((checked + 1))
	scan_file "$f" || failed=1
done

if [ "$failed" -ne 0 ]; then
	echo "ISA check FAILED: forbidden (post-x86-64-v2) instructions found" >&2
	exit 1
fi
echo "ISA check OK: $checked ELF binaries scanned, no AVX/AVX2/FMA/BMI/AES-NI instructions ($go_skipped Go binaries skipped, GOAMD64=v2)"
