#!/bin/bash
# Static BusyBox and mdadm for the installer and recovery initramfs, built from the newest upstream releases
# (the kernel port vendors older prebuilt copies: BusyBox 1.36.1, mdadm 4.3). Downloads are pinned by SHA-256.
# Output: out/initramfs-tools/{busybox,mdadm}, statically linked armhf, stripped.
set -euo pipefail
BUSYBOX_VER=1.38.0
BUSYBOX_SHA256=34f9ea6ff8636f2c9241153b9114eefa9e65674a45318ae1ef95bb5f31c53bb2
MDADM_VER=4.4
MDADM_SHA256=9b488f35ed153df99924b5fe41eed380e8512de8f18a118628cacdd681b1d573
W=/work/work/initramfs-tools; O=/work/out/initramfs-tools; DL=/work/work/downloads
CC_PREFIX=arm-linux-gnueabihf-
mkdir -p "$DL" "$O"; rm -rf "$W"; mkdir -p "$W"
fetch() { # url sha256 file
  [ -f "$DL/$3" ] && echo "$2  $DL/$3" | sha256sum -c --quiet 2>/dev/null && return 0
  curl -fsSL -A 'Mozilla/5.0' -o "$DL/$3.part" "$1" && mv "$DL/$3.part" "$DL/$3"
  echo "$2  $DL/$3" | sha256sum -c --quiet || { echo "checksum mismatch: $3"; rm -f "$DL/$3"; exit 1; }
}
fetch "https://busybox.net/downloads/busybox-$BUSYBOX_VER.tar.bz2" $BUSYBOX_SHA256 busybox-$BUSYBOX_VER.tar.bz2
fetch "https://mirrors.edge.kernel.org/pub/linux/utils/raid/mdadm/mdadm-$MDADM_VER.tar.xz" $MDADM_SHA256 mdadm-$MDADM_VER.tar.xz

# --- BusyBox: ARM defconfig (as the port's vendored copy), static ---
tar -C "$W" -xjf "$DL/busybox-$BUSYBOX_VER.tar.bz2"; cd "$W/busybox-$BUSYBOX_VER"
make -s ARCH=arm CROSS_COMPILE=$CC_PREFIX defconfig >/dev/null
sed -i 's/^# CONFIG_STATIC is not set/CONFIG_STATIC=y/' .config
# tc does not build against current kernel headers (CBQ was removed from the uapi in 6.8); not needed here
sed -i 's/^CONFIG_TC=y/# CONFIG_TC is not set/' .config
make -s ARCH=arm CROSS_COMPILE=$CC_PREFIX oldconfig </dev/null >/dev/null
make -s ARCH=arm CROSS_COMPILE=$CC_PREFIX -j"$(nproc)" busybox 2>&1 | grep -vE 'warning: Using .* in statically linked|^\s*$' || true
${CC_PREFIX}strip busybox; install -m 755 busybox "$O/busybox"
make -s ARCH=arm CROSS_COMPILE=$CC_PREFIX busybox.links >/dev/null; sed 's#.*/##' busybox.links | sort -u > "$O/applets"
echo "$(wc -l < "$O/applets") applets"

# --- mdadm: static, no libudev (none cross-built for armhf), -Wno-error for GCC 14+ on x86-only probe code ---
tar -C "$W" -xJf "$DL/mdadm-$MDADM_VER.tar.xz"; cd "$W/mdadm-$MDADM_VER"
make -s CROSS_COMPILE=$CC_PREFIX CC=${CC_PREFIX}gcc CXFLAGS="-DNO_LIBUDEV" CWFLAGS="-Wno-error" -j"$(nproc)" mdadm.static 2>&1 | grep -v 'in statically linked' || true
${CC_PREFIX}strip mdadm.static; install -m 755 mdadm.static "$O/mdadm"

set +o pipefail                                        # grep -m1 closes the pipe early (SIGPIPE in strings)
file "$O/busybox" "$O/mdadm"
"$O/busybox" 2>/dev/null | head -1 || true          # runs only where qemu-arm binfmt is registered
strings "$O/busybox" | grep -m1 -o "BusyBox v[0-9.]*"
strings "$O/mdadm" | grep -m1 -oE "mdadm - v[0-9.]+"
echo TOOLS_OK
