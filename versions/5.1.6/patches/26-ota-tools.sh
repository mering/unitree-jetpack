# 26-ota-tools.sh — adapt NVIDIA's OTA tools for the one-time upgrade from the factory image.
#
# WHAT:  runs versions/_lib/g1-ota-tools.sh on the BSP: the rootfs updater keeps the new
#        extlinux.conf, with the device's root=.
# WHY:   the payload packs the updater from this BSP; see the script for details.
#
# Sourced by apply_patches() with: $VERSIONS $LFT $SUDO and log()/die() in scope.

$SUDO "$VERSIONS/_lib/g1-ota-tools.sh" "$LFT" || die "OTA tools patch failed"
log "  OTA tools: keep the new extlinux.conf"
