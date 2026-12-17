#!/usr/bin/env bash
# Usage: g1-factory-dtb.sh <kernel.dtb> <hctosys rtc alias, e.g. rtc1>   (replaces the file)
#
# Aligns NVIDIA's stock p3767 + p3768 kernel DTB with Unitree's factory DTB where the devkit's
# defaults don't fit the G1:
# - the battery-backed PMIC RTC gets the alias of the RTC the kernel sets the clock from at boot
#   (CONFIG_RTC_HCTOSYS_DEVICE). R35 reads rtc1, which NVIDIA's DTB gives the SoC RTC; that one
#   starts at 1970 after every power loss.
# - the devkit's camera I2C mux (R35) is off; the G1's cameras are on USB.
set -euo pipefail

[ $# -eq 2 ] || { sed -n '2,9p' "$0" | sed 's/^# \{0,1\}//' >&2; exit 1; }
out="$1" hctosys="$2"
[ -f "$out" ] || { echo "no such DTB: $out" >&2; exit 1; }
[[ "$hctosys" =~ ^rtc[0-9]$ ]] || { echo "not an RTC alias: $hctosys" >&2; exit 1; }
dtb="$(mktemp "$out.XXXXXX")"
trap 'rm -f "$dtb"' EXIT
cp "$out" "$dtb"

pmic_alias="" pmic_path=""
for a in $(fdtget -p "$dtb" /aliases); do
    [[ "$a" =~ ^rtc[0-9]$ ]] || continue
    p="$(fdtget -t s "$dtb" /aliases "$a")"
    case "$p" in */vrs@3c|*/vrs@3c/rtc) pmic_alias="$a" pmic_path="$p" ;; esac
done
[ -n "$pmic_alias" ] || { echo "$out: no alias for the PMIC RTC (vrs@3c)" >&2; exit 1; }
if [ "$pmic_alias" != "$hctosys" ]; then
    other="$(fdtget -t s "$dtb" /aliases "$hctosys")" || { echo "$out: no alias $hctosys" >&2; exit 1; }
    fdtput -t s "$dtb" /aliases "$hctosys" "$pmic_path"
    fdtput -t s "$dtb" /aliases "$pmic_alias" "$other"
fi

# R36 and later have the camera mux only in the camera overlays, not in the base DTB
if fdtget "$dtb" /cam_i2cmux compatible >/dev/null 2>&1; then
    fdtput -t s "$dtb" /cam_i2cmux status disabled
fi

chmod --reference="$out" "$dtb"
mv -f "$dtb" "$out"
