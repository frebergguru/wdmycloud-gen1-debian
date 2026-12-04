#!/bin/bash
# Kernel: get the LS1024A kernel tree, apply this project's config choices, build uImage + modules.
#   KERNEL_SERIES=6.18 (default): the symops port at a pinned commit (linux-stable 6.18, long-term; tested upstream)
#   KERNEL_SERIES=7.4: Linux v7.4-rc5 from kernel.org plus kernel/patches-7.4/ (the port moved to 7.4; NEVER TESTED
#                      on hardware, see docs/KERNEL-7.4.md)
set -euo pipefail
KERNEL_SERIES=${KERNEL_SERIES:-6.18}
KERNEL_REPO=${KERNEL_REPO:-https://github.com/symops/MCG1-6.18.git}
KERNEL_REF=${KERNEL_REF:-11cc9c25b}     # main at linux-stable v6.18.66 (PRs up to #17: PFE TSO, SPACC crypto, defconfig additions)
K74_REPO=${K74_REPO:-https://git.kernel.org/pub/scm/linux/kernel/git/torvalds/linux.git}
K74_TAG=${K74_TAG:-v7.4-rc5}
K=/work/work/MCG1-6.18                  # the kernel tree, whichever series (the installer/recovery/bootscr stages use it)
# the container runs as root; the checkout may be owned by the user (a pre-made local clone)
git config --global --add safe.directory '*'
# which series (and which patch set) the tree in $K holds; another one means starting over
WANT="$KERNEL_SERIES"
[ "$KERNEL_SERIES" = 7.4 ] && WANT="7.4 $K74_TAG $(cat /work/kernel/patches-7.4/*.patch | sha256sum | cut -c1-16)"
HAVE=$(cat "$K/.git/wdmycloud-series" 2>/dev/null || { [ -d "$K/.git" ] && echo 6.18; } || true)
if [ -d "$K/.git" ] && [ "$HAVE" != "$WANT" ]; then
  echo "kernel tree holds '$HAVE', want '$WANT': starting over"; rm -rf "$K"
fi
if [ "$KERNEL_SERIES" = 7.4 ]; then
  if [ ! -d "$K/.git" ]; then
    git clone -q --depth 1 --branch "$K74_TAG" "$K74_REPO" "$K"      # shallow, not partial: no lazy object fetches
    git -C "$K" -c user.name=wdmycloud-build -c user.email=build@localhost am -q /work/kernel/patches-7.4/*.patch
    echo "$WANT" > "$K/.git/wdmycloud-series"
  fi
  cd "$K"; git log --oneline -1
elif [ ! -d "$K/.git" ]; then
  # partial clone only for remote URLs: against a local path git fetches every missing object on demand through a
  # new process during checkout, which on a kernel tree exhausted the memory of the build machine
  case $KERNEL_REPO in
    http://*|https://*|git://*|ssh://*|*@*:*) git clone --filter=blob:none "$KERNEL_REPO" "$K" ;;
    *) git clone "$KERNEL_REPO" "$K" ;;
  esac
  echo "$WANT" > "$K/.git/wdmycloud-series"
fi
if [ "$KERNEL_SERIES" != 7.4 ]; then
  cd "$K"; git fetch -q origin; git checkout -q "$KERNEL_REF"
fi
export ARCH=arm CROSS_COMPILE=arm-linux-gnueabihf-
make ls1024a_defconfig
# --- this project's config on top of the port's defconfig (see kernel/config.fragment for the why) ---
while read -r opt; do
  case $opt in ''|'#'*) continue;; esac
  ./scripts/config --file .config $opt
done < /work/kernel/config.fragment
make olddefconfig
grep -E "^CONFIG_(PHY_LS2014A_SERDES|PHY_LS2014A_USB3|PREEMPT_NONE|MEMCG|BLK_CGROUP|IRQ_TIME_ACCOUNTING|KERNEL_XZ|BTRFS_FS|EXT4_FS)=" .config || true
make -j"$(nproc)" LOCALVERSION= zImage dtbs modules
REL=$(cat include/config/kernel.release)
DTB=$(find arch/arm/boot/dts -name 'ls1024a-wdmycloud.dtb' | head -1)
cat arch/arm/boot/zImage "$DTB" > arch/arm/boot/zImage-w-dtb
mkimage -A arm -O linux -T kernel -C none -a 0x00008000 -e 0x00008000 \
  -n "Linux-$REL-wdmycloud" -d arch/arm/boot/zImage-w-dtb /work/out/uImage
rm -rf /work/work/modinstall && make LOCALVERSION= INSTALL_MOD_PATH=/work/work/modinstall INSTALL_MOD_STRIP=1 modules_install >/dev/null
(cd /work/work/modinstall/lib/modules && tar -cJf /work/out/modules.tar.xz .)
echo "$REL" > /work/out/kernel.release
SIZE=$(stat -c %s /work/out/uImage)
echo "uImage: $SIZE bytes (barebox reads 16 MiB with this project's boot.scr, 10 MiB with the stock one)"
[ "$SIZE" -lt $((16*1024*1024)) ] || { echo "uImage too big"; exit 1; }
echo KERNEL_OK
