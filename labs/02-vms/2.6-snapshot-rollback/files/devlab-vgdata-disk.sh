#!/usr/bin/env bash
# devlab lab 2.6: the volume group vgdata lives in a file (a pretend second disk). At boot,
# devlab-vgdata-disk.service runs this before local file systems are mounted: it attaches the file
# to a loop device (a block device backed by a file) and activates the volume group, so that
# /etc/fstab can mount /dev/vgdata/app on /srv/app. Safe to run more than once.
set -euo pipefail

IMG=/var/lib/devlab/vgdata.img
[ -f "$IMG" ] || exit 0

modprobe dm-snapshot || true
if [ -z "$(losetup -l -n -O NAME -j "$IMG")" ]; then
  losetup --find "$IMG"
fi
udevadm settle || true
# Also starts a snapshot merge that was waiting for the next activation.
vgchange -ay vgdata
