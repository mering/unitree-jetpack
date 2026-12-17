# 12-nvme-layout-newline.sh — end NVIDIA's NVMe partition layout with a newline.
#
# WHY: R35.3.1 ships tools/kernel_flash/flash_l4t_t234_nvme.xml without a final newline.
#      flash.sh reads the layout line by line (limit_boot_chains) and drops the last line,
#      </partition_layout>, so signing the NVMe images fails ("no element found: line 159")
#      while the script still reports success, leaving the NVMe image folder without rootfs
#      and kernel partitions. Later releases end the file with a newline.
#
# Sourced by patch_bsp()/apply_patches() with: $LFT $SUDO and log() in scope.

_f="$LFT/tools/kernel_flash/flash_l4t_t234_nvme.xml"
if [ -n "$(tail -c1 "$_f")" ]; then
    printf '\n' | $SUDO tee -a "$_f" >/dev/null
    log "  NVMe layout: final newline added"
fi
