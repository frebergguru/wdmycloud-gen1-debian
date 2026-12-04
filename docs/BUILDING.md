# Building a release

Everything is built inside one Docker image (`Dockerfile`: Debian 13 with the ARM cross toolchain, debootstrap,
qemu-user-static, u-boot-tools, curl). The Dockerfile runs `apt-get dist-upgrade`, so rebuild the image now and
then to pick up updates: `docker pull debian:trixie && docker build --no-cache -t wdmycloud-build .`

The host needs Docker and, for the root filesystem stage, qemu-user binfmt registration for ARM. Either use the
build image's own Debian `qemu-user-static` (registration lasts until reboot; the second command removes it):

```sh
docker run --rm --privileged wdmycloud-build bash -c '[ -f /proc/sys/fs/binfmt_misc/register ] || mount -t binfmt_misc binfmt_misc /proc/sys/fs/binfmt_misc; cat /usr/lib/binfmt.d/qemu-arm.conf > /proc/sys/fs/binfmt_misc/register'
./build.sh all            # or: kernel | bootscr | tools | installer | recovery | rootfs | release | check
docker run --rm --privileged wdmycloud-build bash -c '[ -f /proc/sys/fs/binfmt_misc/register ] || mount -t binfmt_misc binfmt_misc /proc/sys/fs/binfmt_misc; echo -1 > /proc/sys/fs/binfmt_misc/qemu-arm'
```

or the third-party helper `docker run --privileged --rm tonistiigi/binfmt --install arm`.

Clean before a build someone will install: the stages overwrite their outputs, but a failed or interrupted run
leaves old files in `out/` and objects in `work/MCG1-6.18`. As root (the container writes as root):
`git -C work/MCG1-6.18 clean -fdx; rm -rf out/* work/rootfs work/installer-root work/recovery-root work/modinstall`.

Stages and outputs (all under `out/`):

| stage | script | output | notes |
|---|---|---|---|
| kernel | `kernel/build-kernel.sh` | `uImage`, `modules.tar.xz`, `kernel.release` | clones symops/MCG1-6.18 at `KERNEL_REF` (or, with `KERNEL_SERIES=7.4`, Linux v7.4-rc5 plus `kernel/patches-7.4/`, never tested on hardware: [KERNEL-7.4.md](KERNEL-7.4.md)), applies `kernel/config.fragment`, appended DTB, barebox uImage header |
| bootscr | `boot/build-bootscr.sh` | `boot.scr`, `boot-install.scr` | packed with barebox's own `bareboxenv` tool from the kernel tree, padded to the 1 MiB partition |
| tools | `initramfs-tools/build-tools.sh` | `initramfs-tools/{busybox,mdadm}` | newest BusyBox and mdadm from upstream (SHA-256 pinned), static armhf; replace the port's vendored copies in the installer and recovery initramfs |
| installer | `installer/build-installer.sh` | `installer.uRamdisk` | the port's rescue initramfs with `installer/init` as PID 1 |
| recovery | `recovery/build-recovery.sh` | `recovery`, `startup.sh` | second kernel build (`O=`) with the rescue initramfs embedded |
| rootfs | `rootfs/build-rootfs.sh` | `rootfs.img.xz` | debootstrap minbase + `rootfs/packages.txt` + `rootfs/overlay/`, ext4 image sized to md0 (1999808 KiB) |
| release | `tools/make-release.sh` | `out/release/<version>/` | everything above + `install.sh`, `recover.sh`, `SHA256SUMS`; stops if `tools/check-stripped.sh` finds an unstripped ELF (modules: no debug info) |
| check | `tools/check-release.sh` | | image headers, sizes, rootfs contents, checksums |

A full build takes about 20 minutes on a 16-thread machine with 13 GB RAM (two kernel builds, BusyBox and mdadm,
and a debootstrap under qemu); the `check` stage then runs 38 checks on the result.

## Kernel configuration

`ls1024a_defconfig` from the port, plus `kernel/config.fragment`: the SerDes PHY built in (root on SATA cannot
wait for a module), `PREEMPT_NONE`, no memory/blkio cgroups (measurably faster page-cache writes on this CPU),
IRQ time accounting, Btrfs built in (the installer and recovery initramfs must mount a Btrfs data partition),
kernel-side ATAGS kept on. Modules are installed with `INSTALL_MOD_STRIP=1` (no debug info; a module keeps its
symbol table, which the module loader needs). Change `KERNEL_REF` in `kernel/build-kernel.sh` to move to a newer
upstream commit, and compare with the newest 6.18 release on kernel.org.

From kernel 7.x, `PREEMPT_NONE` only exists on architectures without preemption; on ARM `olddefconfig` then picks
`PREEMPT_VOLUNTARY`, the closest server setting left.

To build from a local kernel tree instead of GitHub, create `work/MCG1-6.18` yourself as a plain `git clone`
first and set `KERNEL_REPO`/`KERNEL_REF` in `kernel/build-kernel.sh` (`build.sh` passes only `VERSION` into the
container). The script uses a partial clone (`--filter=blob:none`) only for remote URLs: against a local path,
git fetches every missing object through a new process during checkout, which exhausted the memory of a 13 GB
build machine and crashed it.

## Root filesystem

`rootfs/build-rootfs.sh` is the whole recipe: package list, overlay, services, default password (`ROOTPW`,
default `mycloud`, expired so the first login must change it), hostname (`HOSTNAME_`, default `wdmycloud`). SSH
host keys and `machine-id` are not in the image; they are generated on first boot. `/etc/wdmycloud-release`
records the version.

Packages whose dependencies have alternatives go in `APT_PKGS` in the script, not in `packages.txt`: debootstrap
always takes the first alternative (wsdd2's `ksmbd-tools | samba` pulled in ksmbd-tools, which conflicts with
samba). After debootstrap the script runs `apt-get dist-upgrade` against trixie-updates and trixie-security, so
the image carries the security fixes of the build date. Samba user `nas` gets `SMBPW` (default `mycloud`). Before
packing, every ELF that still has symbols or `.debug_*` sections is stripped and `tools/check-stripped.sh` must
pass.

## Installer and recovery tools

`initramfs-tools/build-tools.sh` builds static BusyBox and mdadm from the release tarballs, pinned by version and
SHA-256 at the top of the script; `initramfs-tools/apply-tools.sh` puts them into the installer and recovery
initramfs in place of the kernel port's vendored copies and recreates one `bin/<applet>` link per BusyBox applet.
To update: take the new version and the upstream `.sha256` (busybox.net) or `sha256sums.asc` (kernel.org) and
change the four variables. BusyBox's `tc` is left out: it does not build against current kernel headers.

## Limits to keep in mind

- barebox reads a fixed window from partition 5: 16 MiB with this project's `boot.scr`, 10 MiB with the stock
  one. `install.sh` writes the kernel before the new boot script, so a first install must still fit in 10 MiB;
  the XZ-compressed kernel is about 5.6 MiB (with Btrfs built in).
- `mkimage -n` names are cut at 32 characters.
- The rootfs image must be exactly the size of `md0`; the installer warns if the array has a different size.
