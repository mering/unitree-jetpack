# 45-rootfs-nvme-cli.sh — nvme-cli from Ubuntu's archive.
#
# WHY:   step 2 of the upgrade runs R39.2.2's nv_ota_start.sh on this image, and its
#        check_required_utilities refuses to start without `nvme` (efibootmgr/efibootdump are
#        already in the rootfs).
#
# Sourced by apply_patches() with $LFT $SUDO and the _lib verbs (in_image) in scope.

# Ubuntu's sources only: NVIDIA's apt source keeps a <SOC> placeholder until the first boot
in_image sh -c 'apt-get update -o Dir::Etc::SourceParts=/dev/null &&
    apt-get install -y -o Dir::Etc::SourceParts=/dev/null nvme-cli &&
    rm -rf /var/lib/apt/lists/*' || die "installing nvme-cli failed"
log "  nvme-cli installed"
