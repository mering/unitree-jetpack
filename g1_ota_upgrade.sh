#!/usr/bin/env bash
#
# g1_ota_upgrade.sh — apply one OTA step, built by `g1_custom_jetpack.sh ota`, to a G1 over SSH.
#
#   G1_PASSWORD=<password of user> ./g1_ota_upgrade.sh <user@host> <ota/jp<ver>-from-<base>[-bootloader]>
#
# The one-time upgrade from Unitree's factory image (JetPack 5.1.1, L4T 35.3.1) has three steps,
# each run with this script after the previous one booted:
#   1. ota/jp5.1.6-from-R35-3              factory -> intermediate JetPack 5.1.6 (L4T 35.6.4)
#   2. ota/jp7.2.2-from-R35-6              -> JetPack 7.2.2 (L4T 39.2.2), bootloader chain 1
#   3. ota/jp7.2.2-from-R39-2-bootloader   bootloader chain 2 to R39 as well
# Each step checks the device, copies and verifies the payload, starts NVIDIA's nv_ota_start.sh
# and reboots. The device then updates in its recovery kernel and UEFI; the script waits up to
# 45 minutes for the new boot and checks that rootfs and bootloader run the target release.
# The robot must be in ~/.ssh/known_hosts: the password is only sent to that identity. Steps 1
# and 2 replace the whole rootfs, host keys and user included, so afterwards the script accepts
# the new host key and logs in with the user and password of the new image (its version.env).
set -euo pipefail
HERE="$(cd "$(dirname "${BASH_SOURCE[0]}")" && pwd)"

log()  { printf '%(%T)T \033[36m[*]\033[0m %s\n' -1 "$*"; }
ok()   { printf '%(%T)T \033[32m[+]\033[0m %s\n' -1 "$*"; }
die()  { printf '%(%T)T \033[31m[x]\033[0m %s\n' -1 "$*" >&2; exit 1; }
stamp() { while IFS= read -r line || [ -n "$line" ]; do printf '%(%T)T %s\n' -1 "$line"; done; }

[ $# -eq 2 ] || { sed -n '3,17p' "$0" | sed 's/^# \{0,1\}//'; exit 1; }
[ -n "${G1_PASSWORD:-}" ] || die "set G1_PASSWORD to the password of the user on the robot"
target="$1" step_dir="${2%/}"
host="${target#*@}"
step="$(basename "$step_dir")"
[[ "$step" =~ ^jp([0-9.]+)-from-(R[0-9]+-[0-9]+)(-bootloader)?$ ]] || die "not an OTA step directory: $step_dir"
target_jp="${BASH_REMATCH[1]}" base="${BASH_REMATCH[2]}" bootloader_only="${BASH_REMATCH[3]:+yes}"
payload="$step_dir/ota_payload_package.tar.gz"
shopt -s nullglob; tools=("$step_dir"/ota_tools_*_aarch64.tbz2); shopt -u nullglob
[ -f "$payload" ] && [ "${#tools[@]}" -eq 1 ] || die "need the payload and exactly one OTA tools archive in $step_dir"
tools="${tools[0]}"
( cd "$step_dir" && sha256sum --quiet -c SHA256SUMS ) || die "checksums in $step_dir don't match"
[ -f "$HERE/versions/$target_jp/version.env" ] || die "no versions/$target_jp/version.env"
env_value() { sed -n "s/^$1=\"\\(.*\\)\"\$/\\1/p" "$HERE/versions/$target_jp/version.env"; }
target_l4t="$(env_value L4T_VER)"
[ -n "$target_l4t" ] || die "no versions/$target_jp/version.env"

# Password login without a terminal prompt: ssh asks this helper, which prints $SSH_PASS
askpass="$(mktemp)"; new_hosts="$(mktemp)"; ssh_errors="$(mktemp)"
trap 'rm -f "$askpass" "$new_hosts" "$ssh_errors"' EXIT
printf '#!/bin/sh\nprintf "%%s\\n" "$SSH_PASS"\n' >"$askpass"
chmod 700 "$askpass"
export SSH_PASS="$G1_PASSWORD" SSH_ASKPASS="$askpass" SSH_ASKPASS_REQUIRE=force
ssh_opts=(-o ConnectTimeout=10 -o ServerAliveInterval=15 -o LogLevel=ERROR
          -o PubkeyAuthentication=no -o PreferredAuthentications=password,keyboard-interactive)
# Separate from ssh_opts because ssh takes the first value of each option: replaced, not appended,
# once the new rootfs runs
host_key_opts=(-o StrictHostKeyChecking=yes)
remote() { ssh "${ssh_opts[@]}" "${host_key_opts[@]}" "$target" "$@" </dev/null; }
remote_sudo() { printf '%s\n' "$SSH_PASS" | ssh "${ssh_opts[@]}" "${host_key_opts[@]}" "$target" "sudo -S -p '' $1"; }

remote true || die "can't log in to $target with its known host key and G1_PASSWORD (first connect: ssh $target, verify the fingerprint)"
log "checking $target"
remote 'cat /etc/nv_tegra_release; grep -E "^(TNSPEC|COMPATIBLE_SPEC)" /etc/nv_boot_control.conf; df -h / | tail -1'
device_base="$(remote 'sed -nE "s/^# R([0-9]+) \(release\), REVISION: ([0-9]+)\..*/R\1-\2/p" /etc/nv_tegra_release')"
[ "$device_base" = "$base" ] || die "device is on $device_base, this step needs $base"
# The images cover every module SKU, but only SKU 0000 (Orin NX 16 GB) is tested on a G1
remote 'grep -qE "^TNSPEC 3767-[^-]*-0000-.*-jetson-orin-nano-devkit-(nvme0n1p1)?$" /etc/nv_boot_control.conf' ||
    die "device isn't an Orin NX 16 GB (3767 SKU 0000) with board spec jetson-orin-nano-devkit; the plan doesn't cover it"
# From part-number version 305 the module may have a QSPI that R35.6.4 doesn't support (PCN214041)
fab="$(remote 'sed -nE "s/^TNSPEC 3767-([0-9]+)-.*/\1/p" /etc/nv_boot_control.conf')"
[[ "$fab" =~ ^[0-9]+$ ]] && [ "$fab" -lt 305 ] ||
    die "module part-number version '$fab': from 305 on the QSPI may be unsupported by R35.6.4, see docs/ota-upgrade.md"
# nv_ota_start.sh holds the payload, its unpacked tar and the extracted files at once
need_kib=$(( 3 * $(stat -c %s "$payload") / 1024 + 2 * 1024 * 1024 ))
free_kib="$(remote 'df --output=avail -k / | tail -1')"
[ "$free_kib" -ge "$need_kib" ] ||
    die "$((free_kib / 1024 / 1024)) GiB free on /, the update needs $((need_kib / 1024 / 1024)) GiB"
if [ "${target_l4t%%.*}" = 39 ]; then  # R39's nv_ota_start.sh refuses to start without these
    remote 'command -v efibootmgr && command -v efibootdump && command -v nvme' >/dev/null ||
        die "device lacks efibootmgr, efibootdump or nvme, which R39's OTA tools require"
fi
log "bootloader slots:"
slots="$(remote_sudo 'nvbootctrl dump-slots-info')"
printf '%s\n' "$slots"
slot="$(sed -n 's/^Current bootloader slot: *//p' <<<"$slots")"
[ -n "$slot" ] || die "can't read the current bootloader slot"

printf '\033[33m%s\033[0m\n' "Check the battery: the robot must not run out of power during the update (up to ~1 h)."
read -r -p "Battery checked, start the update to JetPack $target_jp ($step)? Type 'yes': " answer
[ "$answer" = yes ] || die "aborted"

log "copying the payload"
remote_sudo 'rm -rf /ota_work'  # left over from an aborted attempt, NVIDIA's tools would reuse it
remote 'rm -rf ~/g1-ota && mkdir ~/g1-ota'
scp "${ssh_opts[@]}" "${host_key_opts[@]}" "$payload" "$tools" "$step_dir/SHA256SUMS" "$target:g1-ota/"
remote 'cd ~/g1-ota && sha256sum --quiet -c SHA256SUMS'

log "starting nv_ota_start.sh"
remote "cd ~/g1-ota && tar xjpf '$(basename "$tools")'"
remote_sudo 'sh -c "cd $HOME/g1-ota/Linux_for_Tegra/tools/ota_tools/version_upgrade && ./nv_ota_start.sh $HOME/g1-ota/ota_payload_package.tar.gz </dev/null"' 2>&1 | stamp ||
    die "nv_ota_start.sh failed, see its output above; the robot was not rebooted"
boot_id="$(remote 'cat /proc/sys/kernel/random/boot_id')"
log "rebooting"
remote_sudo 'systemctl reboot' || true  # the connection drops with the reboot

if [ -z "$bootloader_only" ]; then
    # The new rootfs has new host keys and the image's user and password
    target="$(env_value USERNAME)@$host"
    SSH_PASS="$(env_value PASSWORD)"
    host_key_opts=(-o UserKnownHostsFile="$new_hosts" -o StrictHostKeyChecking=accept-new)
fi
log "waiting for $target to come back (recovery kernel and capsule update run in between)"
sleep 60
deadline=$((SECONDS + 45 * 60))
# Until the new boot answers: a still running old system or the recovery kernel may answer first,
# so a host key accepted from them is forgotten again
until { [ -n "$bootloader_only" ] || : >"$new_hosts"; } &&
      new_boot_id="$(remote 'cat /proc/sys/kernel/random/boot_id' 2>"$ssh_errors")" &&
      [ "$new_boot_id" != "$boot_id" ]; do
    [ "$SECONDS" -lt "$deadline" ] ||
        die "$target didn't accept the login within 45 min; last error: $(tail -1 "$ssh_errors")"
    sleep 15
done
log "$target is back"
remote 'cat /etc/nv_tegra_release; uname -r; tr -d "\0" </proc/device-tree/model; echo'
slots="$(remote_sudo 'nvbootctrl dump-slots-info')"
printf '%s\n' "$slots"
rootfs_l4t="$(remote 'sed -nE "s/^# R([0-9]+) \(release\), REVISION: ([0-9.]+),.*/\1.\2/p" /etc/nv_tegra_release')"
[ "$rootfs_l4t" = "$target_l4t" ] || die "rootfs runs L4T $rootfs_l4t, not $target_l4t: the update didn't take effect"
grep -qE "Current version: *${target_l4t//./\\.}\b" <<<"$slots" ||
    die "the bootloader doesn't run L4T $target_l4t: check the capsule update status above"
# The update writes the other bootloader slot and boots it: on the old slot, it failed or fell back
[ "$(sed -n 's/^Current bootloader slot: *//p' <<<"$slots")" != "$slot" ] ||
    die "the bootloader still boots slot $slot: the bootloader update didn't take effect, check its status above"
remote 'rm -rf ~/g1-ota'  # gone with the rootfs after full steps; left after bootloader-only
ok "step $step done: rootfs and bootloader on L4T $target_l4t"
[ -n "$bootloader_only" ] || ok "log in as $target from now on; its host key is new"
