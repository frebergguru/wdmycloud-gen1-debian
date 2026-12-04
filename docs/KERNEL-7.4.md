# Linux 7.4 for the WD My Cloud (Gen 1): experimental, never tested

> **The 7.4 kernel port has never been tested on hardware.** It compiles without warnings, a complete release
> builds from it and passes all 38 release checks, but it has not booted on a single My Cloud. Use the default
> 6.18 kernel for anything you rely on, and try 7.4 only from RAM first (below).

## What it is

The default kernel is the community port [symops/MCG1-6.18](https://github.com/symops/MCG1-6.18) at linux-stable
6.18.66, a long-term kernel. `kernel/patches-7.4/` moves that port to **Linux v7.4-rc5**, so it can follow the
final 7.4 release, which is expected to become the next long-term kernel. The patches:

| patch | what |
|---|---|
| 0001 | the whole port (drivers for clocks, timer, pin control, GPIO, I2C, SPI, PCIe, SATA/USB3 PHY, reset, watchdog, power-off, crypto, PFE Ethernet and its firmware, device trees, defconfig, rescue initramfs, barebox env tool), applied from 6.18.66 with conflicts resolved |
| 0002 | adaptations to kernel APIs that changed between 6.18 and 7.4 (clock rate rounding, IRQ domains, SPI, PHY fixups, the AES library) |
| 0003 | keeps the board's SPI flash controller off the new "enhanced" SPI path, so it behaves exactly as on 6.18 |
| 0004 | documentation (`PORT-7.4.md` in the kernel tree has the details and the configuration differences) |

Configuration differences that matter: 7.4 has no `PREEMPT_NONE` on ARM (`PREEMPT_VOLUNTARY` is used), and
`ATAGS` is off by default (`kernel/config.fragment` turns it back on). Everything else in the project is the same.

## Building

```sh
KERNEL_SERIES=7.4 ./build.sh all        # release in out/release/<version>-k7.4-untested/
KERNEL_SERIES=7.4 ./build.sh check
```

The kernel stage clones v7.4-rc5 from kernel.org (shallow, about 250 MB) and applies the patches with `git am`.
Switching between `KERNEL_SERIES=6.18` and `7.4` starts the kernel tree over; build one series, keep its
`out/release/` directory, then build the other.

## Testing, step 1: from RAM only

The `recovery` image of a 7.4 release is the 7.4 kernel with the rescue shell, booted over the network through
the stock barebox recovery hook. Nothing is written to the disk:

```sh
cd out/release/<version>-k7.4-untested
sudo ./recover.sh <iface> <nas-mac> <ip-for-the-nas> <this-host-ip> .
# power-cycle the NAS, wait for the TFTP transfers, then:
telnet <ip-for-the-nas>
```

If you get a shell, the kernel, the PFE network driver and its firmware work. Then check (read only):

```sh
dmesg | grep -iE 'pfe|eth0|ata|md|error|warn'   # firmware loaded, link up, SATA up, no errors
cat /proc/partitions                            # sda1 to sda8: SATA through the SerDes PHY works
cat /proc/mdstat                                # md0 assembled
mkdir -p /mnt/data && mount -o ro /dev/sda4 /mnt/data && ls /mnt/data && umount /mnt/data
cat /proc/mtd                                   # the SPI flash with barebox: look, never write
```

Power-cycle the NAS afterwards; it boots from the disk again as before.

## Testing, step 2: the 7.4 kernel on an installed system

Only after step 1 worked, on a box running this project's 6.18 release:

```sh
dd if=/dev/sda5 of=/srv/data/sda5-known-good.img bs=1M count=16      # the 6.18 kernel, to go back
tar -xJf modules.tar.xz -C /lib/modules && depmod -a 7.4.0-rc5        # 7.4 modules next to the 6.18 ones
dd if=uImage of=/dev/sda5 bs=1M conv=fsync && cmp -n "$(stat -c %s uImage)" uImage /dev/sda5 && reboot
```

Watch the status page for a while (network errors, SMART, `md0`, file system errors). To go back:
`dd if=/srv/data/sda5-known-good.img of=/dev/sda5 bs=1M conv=fsync && reboot`. If the box does not come back,
use the network recovery or the disk-out route in [RECOVERY.md](RECOVERY.md) to write the 6.18 `uImage` again.

## Moving to the final 7.4

When v7.4 is released: in a kernel tree with the patches applied, `git rebase --onto v7.4 v7.4-rc5`, export the
series again (`git format-patch --binary v7.4..HEAD -o kernel/patches-7.4/`), set `K74_TAG=v7.4` in
`kernel/build-kernel.sh`, rebuild, and check for new warnings and configuration differences.
