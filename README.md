# Debian 13 firmware for the WD My Cloud (Gen 1)

A plain Linux for the 2013 single-disk WD My Cloud ("gen1", Mindspeed Comcerto 2000 / Freescale LS1024A,
2x Cortex-A9 @ 650 MHz, 256 MB RAM): mainline-based long-term kernel 6.18 ([symops/MCG1-6.18](https://github.com/symops/MCG1-6.18))
plus a minimal Debian 13 (trixie) armhf root filesystem. No WD web UI, no cloud:
SSH, Samba file sharing, an rsync daemon as a backup target, SMART monitoring and a small status page.

| | |
|---|---|
| Kernel | 6.18.66 (long-term), PFE Ethernet with checksum offload, GRO and zero-copy Rx, L2 cache enabled, Btrfs built in. An experimental port to Linux 7.4 is included and has **never been tested on hardware**: [KERNEL-7.4.md](docs/KERNEL-7.4.md) |
| Root filesystem | Debian 13 armhf, ext4 on the stock RAID1 (`/dev/md0`, 2 GB) |
| Data partition | `/srv/data`: the stock ext4 at first; `wdmycloud-format-data` reformats it as Btrfs (erases it, see INSTALL.md), monthly scrub |
| Services | sshd, Samba (SMB2/3, share `shares` = `/srv/data/shares`, user `nas`), wsdd2 (Windows discovery), rsync daemon (TCP 873), smartd (weekly long self-test), chrony, status page on port 80 |
| Firewall | nftables: 22/80/445/873 and wsdd2 (3702, 5355) from private networks only |
| Login | `root` / `mycloud`, password change forced at first login; Samba user `nas` / `mycloud` (change with `smbpasswd nas`) |
| Software | Debian 13 packages including trixie-security as of the build date; BusyBox 1.38.0 and mdadm 4.4 (built from source) in the installer and recovery images; every shipped binary stripped |
| Measured | ~25 MB/s rsync ingest, 55 MB/s raw TCP, 70 MB/s local ext4 writes (the CPU is the limit; measured by the original author on 6.18 with an ext4 data partition) |

The user data partition (`/dev/sda4`, the stock `/DataVolume`) is not touched by the installer. The stock WD
firmware is gone afterwards, though; the installer keeps a copy of the stock kernel and boot script on the data
partition, see [RECOVERY.md](docs/RECOVERY.md) for the way back.

- [INSTALL.md](docs/INSTALL.md): flashing from the stock WD firmware (two reboots, no serial console, no disk pull), including a lost stock password
- [RECOVERY.md](docs/RECOVERY.md): network recovery when the box does not come back, and the disk-out route
- [BACKUP.md](docs/BACKUP.md): nightly rsync snapshots from a Linux client
- [BUILDING.md](docs/BUILDING.md): reproducing every artifact with Docker
- [KERNEL-7.4.md](docs/KERNEL-7.4.md): the experimental 7.4 kernel (never tested on hardware) and how to try it without touching the disk

## Status

The kernel, root filesystem recipe and services are what the author's own My Cloud runs (installed by hand, step by
step, before this pipeline existed). The one-shot path through `install.sh` and the installer initramfs is built
from the same pieces but has not been exercised on hardware yet; treat the first release as a candidate and keep
[RECOVERY.md](docs/RECOVERY.md) at hand. The data partition is never written by the installer, only the 2 GB system
array and the boot partitions.

This tree adds to upstream v0.1 (none of it exercised on hardware yet either):

- Samba file sharing (`\\<nas>\shares`, the stock share layout) and wsdd2 for Windows network discovery.
- ext4 instead of ext3 for the system array; an opt-in `wdmycloud-format-data` that reformats the data partition
  as Btrfs (it erases it), a monthly scrub, and Btrfs built into the kernel so installer and recovery can mount it.
- Kernel 6.18.66, Debian security updates in the image, BusyBox and mdadm from current upstream source.
- `kernel/patches-7.4/`: the kernel port moved to Linux 7.4-rc5 (`KERNEL_SERIES=7.4 ./build.sh all`). It compiles
  and its release passes all checks, but it has **never been tested on hardware**.
- `install.sh`: stricter model check, free-space check before writing, undo instructions if writing the boot
  partitions fails.
- Release stripping enforced by `tools/check-stripped.sh` in the release script.

## What is in a release

| file | what | goes to |
|---|---|---|
| `uImage` | kernel + device tree, barebox format | partition 5 |
| `rootfs.img.xz` | Debian 13 root filesystem, ext4, exactly the size of `md0` | `/dev/md0` (written by the installer) |
| `installer.uRamdisk` | the installer initramfs | partition 6 (temporarily) |
| `boot-install.scr`, `boot.scr` | barebox boot scripts: installer stage, final | partition 7 |
| `recovery` | network recovery image (kernel with embedded rescue shell) | served over TFTP, never written to disk |
| `startup.sh` | barebox network-recovery script that loads `recovery` | served over TFTP |
| `modules.tar.xz` | kernel modules matching `uImage` (also inside the rootfs) | `/lib/modules` when updating only the kernel |
| `kernel.release` | the kernel version string of `uImage` | |
| `install.sh` | the script you run on the stock firmware (or on this Debian, to reinstall) | |
| `recover.sh` | host-side network recovery (DHCP/TFTP in Docker, sends the beacon) | runs on your PC |
| `SHA256SUMS` | checksums of the images | |

## Credits

The kernel port is [symops/MCG1-6.18](https://github.com/symops/MCG1-6.18); the PFE driver and L2 cache work from
this project was merged there. The rescue initramfs and barebox env tooling come from the same tree. The network
recovery hook is a feature of WD's stock barebox; the procedure follows what the community (Fox_exe and others)
documented for it. The installer and recovery images use [BusyBox](https://busybox.net/) and
[mdadm](https://git.kernel.org/pub/scm/utils/mdadm/mdadm.git), built from their release tarballs.

## License

Scripts and configuration in this repository: MIT. The kernel is GPL-2.0, source at the link above.
