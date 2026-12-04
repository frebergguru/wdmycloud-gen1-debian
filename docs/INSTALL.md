# Installing on a WD My Cloud (Gen 1)

What you need: a WD My Cloud gen1 (the 2013 single-bay model; `model=sq` in its kernel command line) running the
stock firmware with SSH enabled, a release of this project, and a Linux/macOS machine on the same network.
No serial console, no opening the case. The procedure takes two reboots and about ten minutes.

**What it does**: replaces the stock kernel and root filesystem (the 2 GB RAID1 `md0` on partitions 1+2) with
Debian 13. The data partition (`/dev/sda4`, mounted as `/DataVolume` on stock, `/srv/data` afterwards) is left
alone, including your shares. The stock firmware itself is gone afterwards; the installer keeps a copy of the stock
kernel, initrd and boot scripts on the data partition (`wdmycloud-install.done/stock-backup/`), and
[RECOVERY.md](RECOVERY.md) explains the way back if you want it.

**What you lose**: the WD web UI, cloud access, AFP, Twonky, the WD mobile apps. What you get is a plain Debian
box with SSH, Samba (SMB2/3) shares, an rsync daemon, SMART monitoring and a status page. Anything else is one
`apt install` away.

## 0. Lost the stock password?

Both resets are WD's own and do not erase your files (back them up anyway if you can):

- **4-second reset**: with the box running, hold the reset button on the back for 4 seconds with a paperclip. The
  dashboard admin password becomes empty and the network goes back to DHCP. It does not reset a changed admin
  user name.
- **40-second reset**: unplug the power, hold the reset button, plug the power back in and keep holding for about
  40 to 45 seconds, then let go. This also resets the admin user name to `admin`. Allow up to 15 minutes.

Then log into the dashboard (`http://<nas-ip>/`, or `http://wdmycloud.local/`) as `admin` with no password. If
neither reset works, the network recovery in [RECOVERY.md](RECOVERY.md) needs no password at all.

## 1. Enable SSH on the stock firmware

Web UI → Settings → Network → SSH: on. Log in as `root` (the stock password is `welc0me`; recent stock versions
force you to change it on first login). Old stock versions need legacy SSH options from a modern client:

```sh
ssh -o HostKeyAlgorithms=+ssh-rsa -o KexAlgorithms=+diffie-hellman-group14-sha1 root@<nas-ip>
```

## 2. Copy the release and run the installer

```sh
scp -O uImage installer.uRamdisk boot-install.scr boot.scr rootfs.img.xz SHA256SUMS install.sh root@<nas-ip>:/DataVolume/
ssh root@<nas-ip> 'cd /DataVolume && bash install.sh'
```

`-O` makes a modern `scp` (OpenSSH 9 and later) use the old SCP protocol; the stock firmware has no SFTP
subsystem for the new default. Add the legacy options from step 1 to both commands if your client needs them.

`install.sh` checks the model (`model=sq`), the partition layout and the free space on the data partition, verifies
the checksums, backs up partitions 5 to 8 to the data partition, writes the kernel to partition 5, the installer
initramfs to partition 6 and the installer boot script to partition 7, then reboots. Nothing is written before
all checks pass. If writing one of the three partitions fails, it stops before rebooting and prints the `dd`
commands that put the stock partitions back: do not reboot in that state.

## 3. Wait

- Reboot 1: barebox loads the new kernel and the installer. The installer assembles `md0`, writes `rootfs.img.xz`
  onto it (about three minutes), writes the final boot script to partition 7, moves the staging directory to
  `wdmycloud-install.done` and reboots.
- Reboot 2: Debian comes up and asks DHCP for an address (the MAC is unchanged, so your router most likely hands
  out the same one). About 100 s after the second reboot the box answers on port 22.

If the box does not answer after ten minutes, the installer has stopped on an error and is waiting with a
telnet shell (`telnet <nas-ip>`, user `root`, no password; `cat /tmp/install.log`). If it does not answer on
telnet either, see [RECOVERY.md](RECOVERY.md).

## 4. First login

```sh
ssh root@<nas-ip>        # password: mycloud -- you are asked to change it immediately
```

Then, in whatever order:

- `http://<nas-ip>/`: the status page (disk usage, SMART, temperature, load, network, rsync daemon, history).
- `/srv/data` is your old `/DataVolume`. The stock `shares/` directory and WD's own directories are still there;
  delete what you do not need.
- Time zone: `dpkg-reconfigure tzdata` (the image ships UTC). Hostname: `hostnamectl set-hostname ...`.
- Backups from a Linux client: [BACKUP.md](BACKUP.md). The rsync daemon listens on 873 for private networks.
- Firewall: `/etc/nftables.conf` allows 22/80/445/873 and wsdd2 (3702, 5355) from RFC 1918 networks; narrow it
  to your subnet if you like.
- SMART: `smartd` runs a short self-test daily at 12:00 and a long one on Sundays at 09:00 (local time);
  warnings land in `/srv/data/.nas-status/smartd-alerts.log` and on the status page.
- Samba: the share `shares` is `/srv/data/shares` (the stock layout, so your old `Public` etc. are in it):
  `\\<nas-ip>\shares` on Windows, `smb://<nas-ip>/shares` on macOS/Linux. User `nas`, password `mycloud`:
  change it at once with `smbpasswd nas`. Windows finds the box under Network through wsdd2 (NetBIOS is off).
  Expect 20 to 30 MB/s; see the README for why the CPU is the limit.

## Optional: Btrfs on the data partition

The installer never touches the data partition, so after the first install it is still the stock ext4. To move it
to Btrfs (checksums on every block, monthly scrub, snapshots per subvolume):

1. Copy everything you want to keep off the box (over Samba, or `rsync` to another machine). **The next step
   erases the whole data partition.**
2. `wdmycloud-format-data` as root. It asks you to type `ERASE sda4`, keeps the stock firmware backup
   (`wdmycloud-install.done/stock-backup/`) by moving it to the system partition and back, formats `/dev/sda4`
   as Btrfs (metadata dup, data single) with the subvolumes `shares` and `backup`, and restarts the services.
3. Copy your files back into `\\<nas-ip>\shares`.

`/etc/fstab` mounts `/dev/sda4` with type `auto`, so a later reinstall works with either filesystem, and the
kernel has Btrfs built in, so the installer and the recovery shell can mount it too. Snapshot example:
`btrfs subvolume snapshot -r /srv/data/shares /srv/data/.snapshots/shares-$(date +%F)`.

## Updating later

A newer `uImage` goes to partition 5 from the running system:

```sh
dd if=/dev/sda5 of=/srv/data/sda5-known-good.img bs=1M count=16
dd if=uImage of=/dev/sda5 bs=1M conv=fsync && cmp -n "$(stat -c %s uImage)" uImage /dev/sda5 && reboot
```

Install the matching `modules.tar.xz` into `/lib/modules` first if the kernel configuration changed
(`vermagic`). A newer root filesystem means running the installer again (it does not touch `/srv/data`, but it
does replace `/etc`, the Samba password database included; copy your changes first). From the running Debian:

```sh
mkdir -p /srv/data/release && cd /srv/data/release   # copy the release files here (scp, Samba)
bash install.sh                                     # same checks and steps as on the stock firmware
```

To try the experimental 7.4 kernel, see [KERNEL-7.4.md](KERNEL-7.4.md): boot it from RAM first, without writing
anything to the disk.
