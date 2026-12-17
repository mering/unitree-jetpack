#!/usr/bin/env bash
# Usage: g1-ota-tools.sh <Linux_for_Tegra>
#
# Adapts NVIDIA's image-based OTA tools (R35 and R39) in a BSP to the G1 upgrade.
set -euo pipefail

tools="$1/tools/ota_tools/version_upgrade"
updater="$tools/nv_ota_rootfs_updater.sh"
[ -f "$updater" ] || { echo "no OTA tools in $1" >&2; exit 1; }

# NVIDIA's rootfs updater restores the device's previous extlinux.conf. Unitree's factory one
# boots its own DTB by an R35 file name, which no newer rootfs contains, so keep the new
# extlinux.conf. Only its root= is taken from the previous one: that PARTUUID names the
# device's APP partition, which the update keeps.
if ! grep -q 'G1: keep the new extlinux.conf' "$updater"; then
    restore='	restore_file "${orig_extlinux_conf}" "${extlinux_conf}"'
    [ "$(grep -cxF "$restore" "$updater")" = 1 ] || { echo "$updater: extlinux restore not found" >&2; exit 1; }
    replacement='	# G1: keep the new extlinux.conf, with root= of the previous one
	# A failure here would abort the updater after the rootfs is written, so only warn
	local g1_root=""
	[ -f "${orig_extlinux_conf}" ] && g1_root="$(grep -m1 -E "^[[:space:]]*APPEND[[:space:]]" "${orig_extlinux_conf}" |
		grep -oE "(^|[[:space:]])root=[^[:space:]]+" | head -1 | tr -d "[:space:]" || true)"
	if [ -z "${g1_root}" ]; then
		echo "Warning: no root= in the previous extlinux.conf, keeping the new one unchanged"
	else
		cp "${orig_extlinux_conf}" "${extlinux_conf}.ota-base"
		if grep -qE "^[[:space:]]*APPEND.*[[:space:]]root=" "${extlinux_conf}"; then
			sed -i -E "/^[[:space:]]*APPEND/s#([[:space:]])root=[^[:space:]]+#\\1${g1_root}#" "${extlinux_conf}"
		else
			sed -i -E "/^[[:space:]]*APPEND/s#\$# ${g1_root}#" "${extlinux_conf}"
		fi
		echo "Kept the new extlinux.conf with ${g1_root}"
	fi'
    RESTORE="$restore" REPLACEMENT="$replacement" perl -0pi -e 's/^\Q$ENV{RESTORE}\E$/$ENV{REPLACEMENT}/m' "$updater"
    grep -q 'G1: keep the new extlinux.conf' "$updater"
fi

