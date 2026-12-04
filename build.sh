#!/bin/bash
# Build orchestrator. Everything runs inside the Docker image built from ./Dockerfile; the host only needs Docker
# and (for the rootfs stage) qemu-user binfmt for ARM:  docker run --privileged --rm tonistiigi/binfmt --install arm
#
#   ./build.sh kernel      -> out/uImage, out/modules.tar.xz, work/MCG1-6.18 (clone of the kernel port)
#   ./build.sh bootscr     -> out/boot.scr, out/boot-install.scr
#   ./build.sh tools       -> out/initramfs-tools/{busybox,mdadm} (newest upstream, static) for installer/recovery
#   ./build.sh installer   -> out/installer.uRamdisk           (needs kernel)
#   ./build.sh recovery    -> out/recovery                     (needs kernel)
#   ./build.sh rootfs      -> out/rootfs.img.xz                (needs kernel)
#   ./build.sh release     -> out/release/<version>/ with SHA256SUMS, install.sh and recover.sh
#   ./build.sh check       -> sanity checks on out/ (headers, sizes, rootfs contents)
#   ./build.sh all         -> all of the above
#   KERNEL_SERIES=7.4 ./build.sh ...  -> the same with the Linux 7.4 port (kernel/patches-7.4, NEVER TESTED on hardware)
set -euo pipefail
cd "$(dirname "$0")"
IMAGE=wdmycloud-build
VERSION=${VERSION:-$(git describe --tags --always --dirty 2>/dev/null || date +%Y%m%d)}
[ "${KERNEL_SERIES:-6.18}" = 7.4 ] && case $VERSION in *-k7.4*) ;; *) VERSION="$VERSION-k7.4-untested" ;; esac
mkdir -p out work
docker image inspect $IMAGE >/dev/null 2>&1 || docker build -t $IMAGE .
run() { local n; n=$(basename "$1" .sh); docker run --rm --name "wdmycloud-build-$n" -v "$PWD":/work -w /work -e VERSION="$VERSION" -e KERNEL_SERIES="${KERNEL_SERIES:-6.18}" "${@:2}" $IMAGE bash "$1"; }
stage() {
  case $1 in
    kernel)    run kernel/build-kernel.sh ;;
    bootscr)   run boot/build-bootscr.sh ;;
    tools)     run initramfs-tools/build-tools.sh ;;
    installer) run installer/build-installer.sh ;;
    recovery)  run recovery/build-recovery.sh ;;
    rootfs)    run rootfs/build-rootfs.sh --privileged ;;   # debootstrap: chroot + mknod + binfmt
    release)   run tools/make-release.sh ;;
    check)     run tools/check-release.sh ;;
    all)       for s in kernel bootscr tools installer recovery rootfs release; do stage $s; done ;;
    *) echo "usage: $0 {kernel|bootscr|tools|installer|recovery|rootfs|release|check|all}"; exit 1 ;;
  esac
}
stage "${1:-all}"
