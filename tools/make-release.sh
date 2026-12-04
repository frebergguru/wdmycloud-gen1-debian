#!/bin/bash
# Collect a release directory: artifacts, install.sh, checksums.
set -euo pipefail
V=${VERSION:-unknown}; D=/work/out/release/$V
# rule: every shipped ELF stripped (modules: no debug info). Checks the trees the images are packed from
# (rootfs.img, installer.uRamdisk, recovery's initramfs) and modules.tar.xz itself; stops the release on any hit.
for t in /work/work/rootfs /work/work/installer-root /work/work/recovery-root /work/out/modules.tar.xz; do
  [ -e "$t" ] || { echo "missing $t (build it first)"; exit 1; }
  /work/tools/check-stripped.sh "$t" || { echo "RELEASE STOPPED: unstripped files in $t"; exit 1; }
done
mkdir -p "$D"
for f in uImage installer.uRamdisk boot-install.scr boot.scr rootfs.img.xz recovery startup.sh modules.tar.xz kernel.release; do
  [ -f /work/out/$f ] || { echo "missing out/$f"; exit 1; }; cp /work/out/$f "$D/"
done
cp /work/tools/install.sh /work/recovery/recover.sh "$D/"
(cd "$D" && sha256sum uImage installer.uRamdisk boot-install.scr boot.scr rootfs.img.xz recovery startup.sh modules.tar.xz > SHA256SUMS)
# the container runs as root; hand the outputs back to the user who owns the checkout
chown -R --reference=/work/build.sh /work/out 2>/dev/null || true
ls -la "$D"; echo RELEASE_OK
