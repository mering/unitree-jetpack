# 05-dram-pcn-package.sh — NVIDIA's Orin DRAM package (memory BCTs, BPMP DTBs) over the BSP.
#
# WHY: Orin NX 16 GB modules from part-number version 301 (PCN209760) and 302 (PCN211361) on
#      carry DRAM parts that R35.3.1's memory BCT doesn't support; the G1 Orins are version
#      303. Without the package, flashing stops at "Sending blob ... timeout in USB write" and
#      an R35.3.1 bootloader in QSPI doesn't boot (the board falls back to recovery mode).
#      R35.6 supports these parts natively.
#
# Sourced by patch_bsp()/apply_patches() with: $LFT $BSP_PARENT $DOWNLOADS $SUDO, log() and
# fetch_verify() in scope.

_tb="$DOWNLOADS/$(basename "$DRAM_PCN_URL")"
fetch_verify "$DRAM_PCN_URL" "$DRAM_PCN_SHA256" "$_tb"
$SUDO tar xpf "$_tb" -C "$BSP_PARENT"
log "  Orin DRAM package applied ($(basename "$_tb"))"
