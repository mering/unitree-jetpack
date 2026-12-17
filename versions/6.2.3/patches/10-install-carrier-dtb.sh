# 10-install-carrier-dtb.sh — adapt NVIDIA's stock kernel DTB(s) to the G1 carrier.
#
# WHAT:  for every DTB in $DTBS (version.env) in kernel/dtb/, where flash.sh and the OTA generator
#        sign from:
#        - versions/_lib/g1-usb-dtb.sh: the carrier's USB wiring and a board-version string
#        - versions/_lib/g1-factory-dtb.sh: RTC order and camera mux as in Unitree's factory DTB,
#          given the RTC this kernel sets the clock from (CONFIG_RTC_HCTOSYS_DEVICE)
# WHY:   the G1 carrier pairs every SuperSpeed port with the USB2 port of the same number,
#        uses lane usb3-0 for the flashing USB-C and has a third SuperSpeed port (usb3-2);
#        see docs/usb-mapping.md and the scripts' headers.
#
# Sourced by apply_patches() with: $HERE $VERSIONS $LFT $DTBS $JP_VER $L4T_VER $SUDO and
# log()/die() in scope.

_hctosys="$(tar xjf "$LFT/kernel/kernel_headers.tbz2" --wildcards --to-stdout '*/.config' 2>/dev/null |
    sed -n 's/^CONFIG_RTC_HCTOSYS_DEVICE="\(rtc[0-9]\)"$/\1/p' | sort -u)"
[[ "$_hctosys" =~ ^rtc[0-9]$ ]] ||
    die "can't read CONFIG_RTC_HCTOSYS_DEVICE from kernel/kernel_headers.tbz2 (got '$_hctosys')"
for _d in $DTBS; do
    [ -f "$LFT/kernel/dtb/$_d" ] || die "missing stock DTB: kernel/dtb/$_d"
    _variant=""; case "$_d" in *-super.dtb) _variant="-super" ;; esac
    _stamp="g1nx-jetpack$JP_VER$_variant-robolegion-r$L4T_VER-$(date +%Y%m%d)-v$(cut -d. -f1-2 "$HERE/VERSION")"
    $SUDO "$VERSIONS/_lib/g1-usb-dtb.sh" "$LFT/kernel/dtb/$_d" "$_stamp" || die "USB DTB patch failed: $_d"
    $SUDO "$VERSIONS/_lib/g1-factory-dtb.sh" "$LFT/kernel/dtb/$_d" "$_hctosys" || die "factory DTB patch failed: $_d"
    log "  DTB for the G1 carrier -> $_d ($_stamp, clock from $_hctosys)"
done
