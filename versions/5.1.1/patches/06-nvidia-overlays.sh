# 06-nvidia-overlays.sh — NVIDIA's R35.3.1 bootloader overlays that Unitree's factory image contains.
#
# WHAT:  mb1_35.3.1_overlay.tbz2 (MB1 and SC7 firmware; NVIDIA: for booting below -20 °C) and
#        overlay_xusb_35.3.1.tbz2 (XUSB firmware), from NVIDIA's Jetson Linux R35.3.1 page.
# WHY:   the factory QSPI of a G1 (read on 2026-12-15) contains exactly these binaries
#        on top of stock R35.3.1 and the DRAM package (05).
#
# Sourced by patch_bsp()/apply_patches() with: $BSP_PARENT $DOWNLOADS $SUDO, log() and
# fetch_verify() in scope.

for _ov in "$MB1_OVERLAY_URL $MB1_OVERLAY_SHA256" "$XUSB_OVERLAY_URL $XUSB_OVERLAY_SHA256"; do
    read -r _url _sha <<<"$_ov"
    _tb="$DOWNLOADS/$(basename "$_url")"
    fetch_verify "$_url" "$_sha" "$_tb"
    $SUDO tar xpf "$_tb" -C "$BSP_PARENT"
    log "  $(basename "$_tb") applied"
done
