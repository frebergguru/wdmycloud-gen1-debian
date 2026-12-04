#!/bin/bash
# Put this project's BusyBox and mdadm (initramfs-tools/build-tools.sh) into an initramfs tree in place of the
# kernel port's vendored copies, and recreate one bin/<applet> -> busybox link per applet of the new BusyBox.
# Usage: apply-tools.sh <initramfs root>
set -euo pipefail
R=$1; T=/work/out/initramfs-tools
[ -x "$T/busybox" ] && [ -x "$T/mdadm" ] && [ -s "$T/applets" ] || { echo "run the tools stage first"; exit 1; }
find "$R/bin" -type l -lname busybox -delete
install -m 755 "$T/busybox" "$R/bin/busybox"
install -m 755 "$T/mdadm" "$R/sbin/mdadm"
while read -r a; do [ -e "$R/bin/$a" ] || [ -L "$R/bin/$a" ] || ln -s busybox "$R/bin/$a"; done < "$T/applets"
for a in sh mount mdev udhcpc telnetd ifconfig insmod xzcat dd sha256sum cmp reboot; do
  [ -e "$R/bin/$a" ] || { echo "initramfs: applet $a missing from the new BusyBox"; exit 1; }
done
set +o pipefail
echo "initramfs tools: $(strings "$R/bin/busybox" | grep -m1 -o 'BusyBox v[0-9.]*'), $(strings "$R/sbin/mdadm" | grep -m1 -oE 'mdadm - v[0-9.]+')"
