#!/usr/bin/env bash
# Run `g1_custom_jetpack.sh [-j <ver>] init|ota|clean ...` as root in an Ubuntu container, so
# building needs no sudo on the host. flash/backup/restore/status need the USB device and an NFS
# server and run on the host.
#
# NVIDIA's tools need root: apply_binaries creates device nodes in the rootfs, flash.sh and the
# OTA generator build images through loop devices and mount. The container is not privileged:
# on top of Docker's default capabilities (MKNOD, CHOWN, SYS_CHROOT, ...) it only gets
# CAP_SYS_ADMIN (mount, loop setup), /dev/loop-control and access to loop block devices
# (major 7). That guards against accidents, not against a malicious BSP. Loop devices belong to
# the host kernel: a host lock allows one run at a time, and the exit trap detaches the loop
# devices backed by files of the BSP it builds (for ota: of this repository).
# bsp/ stays owned by root (the rootfs needs real ownership); remove it with `clean`.
# The host's qemu-aarch64 binfmt handler must be registered with the F flag (Fedora's is).
set -euo pipefail
HERE="$(cd "$(dirname "${BASH_SOURCE[0]}")" && pwd)"
# The command word and JetPack version among g1_custom_jetpack.sh's arguments
cmd="" jp="${G1_JP:-}" next_is_jp=false
for arg in "$@"; do
    if $next_is_jp; then jp="$arg"; next_is_jp=false; continue; fi
    case "$arg" in
        -j|--jetpack) next_is_jp=true ;;
        -j=*|--jetpack=*) jp="${arg#*=}" ;;
        -*) ;;
        *) [ -n "$cmd" ] || cmd="$arg" ;;
    esac
done
[ -n "$jp" ] || { echo "container.sh needs the JetPack version (-j <ver> or G1_JP)" >&2; exit 1; }
case "$cmd" in
    init|ota|clean) ;;
    *) echo "container.sh runs init, ota and clean only, not '$cmd'" >&2; exit 1 ;;
esac

exec 9>"$HERE/.container.lock"
flock -n 9 || { echo "another container.sh run is active" >&2; exit 1; }

# R35 BSPs on Ubuntu 22.04; R39 on 24.04, whose GCC 13 cross compiler matches NVIDIA's kernel
# (out-of-tree modules). Packages: the tools of NVIDIA's tools/l4t_flash_prerequisites.sh that
# init and ota use, plus the patches'.
case "$jp" in
    5.*) ubuntu=22.04 extra="cmake gcc-aarch64-linux-gnu make" ;;
    *)   ubuntu=24.04 extra="bc binutils-aarch64-linux-gnu bison cmake flex gcc-13-aarch64-linux-gnu libelf-dev libssl-dev make" ;;
esac
image="g1-jetpack-build:$ubuntu"
docker build -q -t "$image" - >/dev/null <<DOCKERFILE
FROM docker.io/library/ubuntu:$ubuntu
RUN apt-get update && DEBIAN_FRONTEND=noninteractive apt-get install -y --no-install-recommends \
        abootimg binutils bzip2 ca-certificates cpio cpp device-tree-compiler dosfstools \
        e2fsprogs file gdisk iproute2 kmod lbzip2 libxml2-utils lz4 mount nfs-kernel-server \
        openssh-client openssl parted patch perl python-is-python3 python3 python3-yaml qemu-user-static rsync sudo \
        unzip util-linux uuid-runtime wget xmlstarlet xxd zlib1g zstd $extra \
    && { [ ! -e /usr/bin/aarch64-linux-gnu-gcc-13 ] || ln -sf aarch64-linux-gnu-gcc-13 /usr/bin/aarch64-linux-gnu-gcc; } \
    && rm -rf /var/lib/apt/lists/*
DOCKERFILE

# Runs as root inside the container
inner='
set -euo pipefail
for n in $(seq 0 255); do [ -e /dev/loop$n ] || mknod -m 660 /dev/loop$n b 7 $n; done
# Loop devices that exist before this run, e.g. from a flash running on the host
preexisting="$(losetup -n -O NAME)"
cleanup() {
    losetup -n -O NAME,BACK-FILE | while read -r dev file; do
        grep -qxF "$dev" <<<"$preexisting" && continue
        case "$file" in "$DETACH_PREFIX"*) echo "detaching $dev ($file)"; losetup -d "$dev" || true ;; esac
    done
    for d in downloads ota; do [ ! -d "$d" ] || chown -R "$HOST_UID:$HOST_GID" "$d"; done
}
trap cleanup EXIT
# As PID 1, bash only handles signals between commands: run the build in the background and
# forward INT/TERM to the whole process group (PID 1 itself ignores it), so the build tools stop
# and the EXIT trap runs on Ctrl-C and docker stop too. A background job reads /dev/null unless
# stdin is passed explicitly (clean asks for confirmation).
exec 3<&0
./g1_custom_jetpack.sh "$@" <&3 &
child=$!
trap "kill -TERM 0 2>/dev/null || true; wait $child || true; exit 130" INT TERM
wait "$child"
'

# init and clean only touch bsp/<jp>, so a flash from another BSP may run on the host meanwhile.
# The OTA generator also uses the base release's BSP: don't flash on the host during `ota`, whose
# cleanup could detach the flash's loop devices.
detach_prefix="$HERE/bsp/$jp/"; [ "$cmd" = ota ] && detach_prefix="$HERE/"

tty=(); [ -t 0 ] && tty=(-t)
# Docker's default AppArmor profile denies mount even with CAP_SYS_ADMIN
apparmor=(); [ "$(cat /sys/module/apparmor/parameters/enabled 2>/dev/null)" = Y ] && apparmor=(--security-opt apparmor=unconfined)
docker run --rm -i "${tty[@]}" "${apparmor[@]}" \
    --cap-add SYS_ADMIN \
    --device /dev/loop-control \
    --device-cgroup-rule 'b 7:* rmw' \
    -e HERE="$HERE" -e DETACH_PREFIX="$detach_prefix" -e HOST_UID="$(id -u)" -e HOST_GID="$(id -g)" -e G1_NO_HOST_INSTALL=1 -e G1_JP="$jp" \
    -e USER=root \
    -v "$HERE:$HERE" -w "$HERE" \
    "$image" bash -c "$inner" bash "$@"
