# One-time OTA upgrade: factory JetPack 5.1.1 → JetPack 7.2.2

Upgrades a G1's Orin NX from Unitree's factory image (L4T 35.3.1) to JetPack 7.2.2 (L4T 39.2.2)
over SSH, without opening the robot. Every step replaces the whole rootfs, settings included;
Ansible sets the robot up from scratch afterwards.

```mermaid
flowchart LR
    F[factory<br>L4T 35.3.1] -->|1: jp5.1.6-from-R35-3| I[L4T 35.6.4]
    I -->|2: jp7.2.2-from-R35-6| R[L4T 39.2.2<br>bootloader chain 1]
    R -->|3: jp7.2.2-from-R39-2-bootloader| D[L4T 39.2.2<br>both chains]
```

- Step 1 exists because R39's OTA tools only accept R35.5 or R35.6 as a base; R35.6's accept 35.3.
- Step 3 updates the second bootloader chain, as NVIDIA's R35 → R39 procedure requires
  (`tools/ota_tools/version_upgrade/Image_based_OTA_Examples.md`, cases 11 and 13).
- The recovery USB-C and the PWR/REC buttons are inside the chest: a failed step on a closed
  robot means opening it and flashing over USB.
- Orin NX modules with part-number version 305 or later may carry a GigaDevice QSPI (NVIDIA
  PCN214041) that R35.6.4 doesn't support, and NVIDIA offers no overlay for it. The plan covers
  earlier modules only.

## Build (x86 host)

For an R35 base,
NVIDIA's generator also needs that release's BSP: it takes the tools that run in the device's old
recovery kernel during the update from its rootfs. We build the full 5.1.1 for that instead of
unpacking only its sample rootfs, because the test robots and USB flashing need it anyway.

```bash
./g1_custom_jetpack.sh -j 5.1.1 init
./g1_custom_jetpack.sh -j 5.1.6 init
./g1_custom_jetpack.sh -j 7.2.2 init
./g1_custom_jetpack.sh -j 5.1.6 ota R35-3
./g1_custom_jetpack.sh -j 7.2.2 ota R35-6
./g1_custom_jetpack.sh -j 7.2.2 ota R39-2 bootloader-only
```

`./container.sh` takes the same arguments and runs them in a container instead.

The payloads and NVIDIA's OTA tools land in `ota/`. Flashing over USB (`g1_custom_jetpack.sh -j
<ver> flash all`, with sudo) is the fallback.

## Apply (per robot, one step at a time)

Check the battery first: the robot must not run out of power during a step.

```bash
ssh unitree@<robot>   # once, to verify and store its host key
G1_PASSWORD=<factory password> ./g1_ota_upgrade.sh unitree@<robot> ota/jp5.1.6-from-R35-3
G1_PASSWORD=123 ./g1_ota_upgrade.sh unitree@<robot> ota/jp7.2.2-from-R35-6
G1_PASSWORD=123 ./g1_ota_upgrade.sh unitree@<robot> ota/jp7.2.2-from-R39-2-bootloader
```

The script only sends the password to the robot's known host key. Steps 1 and 2 replace the
rootfs and with it the host key: the script accepts the new key for its own reconnect, then
remove the old entry (`ssh-keygen -R <robot>`) and store the new one before the next step.
After each step it checks that the robot rebooted and that rootfs and bootloader run the target
release. Step 2 needs `nvme` on the intermediate image (`45-rootfs-nvme-cli.sh`), because R39's
`nv_ota_start.sh` refuses to start without it.

## Changes to NVIDIA's OTA tools

- The rootfs updater keeps the new `extlinux.conf` and only takes `root=` from the device's
  previous one. NVIDIA's restores the previous file, whose `FDT` line in Unitree's factory image
  names an R35 DTB that newer rootfs don't contain.

## Rehearsing on a test robot

On a spare SSD, recreate the factory boot path:

1. `sudo ./g1_custom_jetpack.sh -j 5.1.1 flash all`: R35.3.1 firmware and rootfs. The firmware is
   built like Unitree's factory QSPI: stock R35.3.1 with NVIDIA's DRAM package (the G1 modules,
   part-number version 303, carry DRAM that stock R35.3.1 can't train) and NVIDIA's MB1/SC7 and
   XUSB overlays.
2. Copy Unitree's factory DTB and `extlinux.conf` from `versions/5.1.1/factory/` (git-ignored;
   taken from a factory SSD) to `/boot/dtb/` and `/boot/extlinux/`, keeping the flashed
   `extlinux.conf`'s `root=`. That is the case the `extlinux.conf` change above handles.

Only the version stamp (factory `0.0.1`, ours `35.3.1`) and the kernel DTB inside UEFI differ from
a factory bootloader; NVIDIA's OTA version check accepts both.
