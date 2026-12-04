# Recovery without a serial console

The stock WD barebox has a network recovery hook that survives anything you do to the disk: during the first
seconds after power-on it listens for an ICMP echo request whose payload is `WD-ICMP-BEACON`, sent to the
board's MAC address. On receipt it runs DHCP, fetches `startup.sh` from the TFTP server named by DHCP, and that
script TFTPs and boots a recovery kernel. This project ships such a kernel (`recovery`: the same kernel as `uImage`
with a rescue shell embedded: BusyBox 1.38.0, mdadm 4.4, Btrfs and ext4 built in) and the host-side script that
serves it (dnsmasq in an `alpine:3.25` container).

The recovery kernel runs from RAM and writes nothing to the disk by itself, which also makes it the safe way to
try a new kernel: serve a `recovery` image built from that kernel and see whether network, disk and RAID come up
(see [KERNEL-7.4.md](KERNEL-7.4.md)).

## When

- The box does not answer ping or telnet ten minutes after a reboot.
- You flashed a kernel that does not boot.
- You want the stock firmware back.
- You want to test a new kernel without installing it.

## How

On a Linux host on the same L2 segment (same switch, no VLAN in between), with Docker:

```sh
sudo ./recover.sh <iface> <nas-mac> <ip-to-give-the-nas> <this-host-ip> <dir with recovery + startup.sh>
# e.g. sudo ./recover.sh eth0 00:90:a9:12:34:56 192.168.1.50 192.168.1.10 .
```

The MAC is printed on the label under the box. The script starts dnsmasq (DHCP + TFTP) and sends the beacon
once a second. Now power-cycle the NAS. Within ~30 s the dnsmasq log shows the DHCP lease and the two TFTP
transfers; a minute later:

```sh
telnet <ip-to-give-the-nas>        # root, no password; busybox shell with mdadm, dd, xz, tar
```

Note: the board asks for `startup.sh` at the TFTP root, not inside any directory; `recover.sh` serves it there.

## Inside the recovery shell

```sh
mdadm --assemble --run --update=super-minor /dev/md0 /dev/sda1 /dev/sda2   # as md0, never md127: 0.90 metadata remembers the minor
mkdir -p /mnt/data && mount /dev/sda4 /mnt/data          # your data partition
ls /mnt/data/wdmycloud-install.done/stock-backup/        # sda5.img sda6.img sda7.img sda8.img (from install.sh)
```

Put back a known-good kernel:

```sh
dd if=/mnt/data/sda5-known-good.img of=/dev/sda5 bs=1M
```

Re-run the installer (e.g. after a broken root filesystem): copy a release into `/mnt/data/wdmycloud-install/`
(`rootfs.img.xz`, `boot.scr`, `SHA256SUMS`), write `installer.uRamdisk` to `/dev/sda6` and `boot-install.scr` to
`/dev/sda7`, `reboot -f`.

Back to the stock firmware: the stock root filesystem on `md0` is gone, so this needs WD's own recovery image
(community mirrors of `Recovery.zip` for the gen1, telnet `root`/`mycloud`) or a WD firmware `.bin`, plus the stock
partition images from `stock-backup/` for partitions 5-8. The data partition is untouched either way, but if you
reformatted it as Btrfs (`wdmycloud-format-data`), the stock firmware cannot read it: copy your files off and
reformat it as ext4 (`mkfs.ext4 -L DataVolume /dev/sda4`) before going back to stock.

## If the beacon does not work

Pull the disk (the case clips apart), attach it to a Linux PC (SATA port or SATA-to-USB adapter) and write the
release there. Barebox in the SPI flash is never written by anything in this project, so the box always gets as
far as loading whatever is on partition 5.

| broken | write | to |
|---|---|---|
| kernel | `uImage` | partition 5 |
| boot script | `boot.scr` | partition 7 |
| system | `rootfs.img.xz` | the RAID1 of partitions 1+2, assembled as `md0` |

```sh
lsblk -o NAME,SIZE,MODEL            # the NAS disk has 8 partitions; below it is /dev/sdX. Check twice: dd to the
                                    # wrong letter overwrites the PC's own disk
sha256sum -c SHA256SUMS
sudo dd if=uImage   of=/dev/sdX5 bs=1M conv=fsync
sudo dd if=boot.scr of=/dev/sdX7 bs=1M conv=fsync
cat /proc/mdstat                    # many PCs auto-assemble the array as md127: sudo mdadm --stop /dev/md127
sudo mdadm --assemble --run --update=super-minor /dev/md0 /dev/sdX1 /dev/sdX2
xzcat rootfs.img.xz | sudo dd of=/dev/md0 bs=1M conv=fsync
sudo mdadm --stop /dev/md0; sync
```

The array must be assembled as `md0`: its 0.90 metadata stores the number it was last assembled under, and an
array stored as `md127` leaves the box without `/dev/md0` on the next boot (it panics and reboots in a loop).
`uImage` and `boot.scr` belong together: the project's boot script tells the kernel the root filesystem is ext4.
The data partition (`sdX4`) is never touched; a PC can read it whether it is ext4 or Btrfs.
