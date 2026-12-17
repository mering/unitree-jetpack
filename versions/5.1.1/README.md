# JetPack 5.1.1 — factory release

**L4T 35.3.1** · kernel **5.10.104-tegra** · Ubuntu 20.04

The release of Unitree's factory image, built like Unitree's factory boot firmware: NVIDIA's
R35.3.1 with NVIDIA's Orin DRAM package and MB1/SC7 and XUSB overlays.

Two uses:

- **OTA base BSP:** NVIDIA's R35 OTA generator needs the BSP of the device's release
  (`BASE_BSP`) to build the first upgrade step.
- **Test robots back to the factory state:** `flash all`, then copy Unitree's DTB and
  `extlinux.conf` from `factory/` (git-ignored; taken from a factory SSD) to `/boot/dtb/` and
  `/boot/extlinux/`, keeping the flashed `extlinux.conf`'s `root=`; see
  [docs/ota-upgrade.md](../../docs/ota-upgrade.md#rehearsing-on-a-test-robot).

> **Orin NX modules with part-number version 305 or later** may carry a GigaDevice QSPI
> (NVIDIA PCN214041), which R35.3.1 doesn't support without NVIDIA's
> `t234-pcn214041-qspi-35.3.1.tbz2` overlay. This version doesn't apply it.

Patches: `05` NVIDIA's Orin DRAM package (G1 Orin NX modules are part-number version 303, whose DRAM
stock R35.3.1 can't train), `06` NVIDIA's MB1/SC7 and XUSB overlays (as in Unitree's factory
bootloader), `10` carrier DTB, `12` final newline in NVIDIA's NVMe layout, `14` R39's nfs-server
fallback for the network flash on non-Ubuntu hosts, `20` MB2 EEPROM read size 0, `25` OTA recovery
image on OpenSSH ≥ 10 hosts, `30` user, `40` static IP.
