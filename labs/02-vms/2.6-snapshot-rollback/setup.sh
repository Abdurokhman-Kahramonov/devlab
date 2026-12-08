#!/usr/bin/env bash
# Lab 2.6 (web1): an LVM volume group vgdata on a 400 MB file (a pretend second disk, attached at
# every boot by devlab-vgdata-disk.service), with the logical volume app (200 MB, ext4) mounted at
# /srv/app from /etc/fstab and ~190 MB free for a snapshot. /srv/app holds the order app's data
# (version 1.4.2) and its manifest; /usr/local/bin/upgrade-app is a "migration" that ruins the data
# and logs `lvs` for the check (D20), /usr/local/bin/app-selfcheck checks the data.
# Safe to run more than once: the volume group is rebuilt from scratch.
set -euo pipefail

LAB=2.6-snapshot-rollback
ANSWERS=/var/lib/devlab/$LAB
IMG=/var/lib/devlab/vgdata.img
MNT=/srv/app

# The lab kernels don't load dm-snapshot at boot (step 4 spike): load it now and at every boot.
modprobe dm-snapshot
echo dm-snapshot >/etc/modules-load.d/devlab-dm-snapshot.conf

# Start/Reset restore the clean snapshot first, so this only matters when setup runs again on a VM
# where the learner already worked: unmount everything that comes from vgdata (the app, a snapshot
# or a practice volume mounted somewhere), remove the volume group and its loop device.
awk '$1 ~ "^/dev/mapper/vgdata-" {print $2}' /proc/mounts | sort -r | while read -r m; do
  if ! umount "$m"; then
    echo "Can't unmount $m: something still uses it (a shell whose folder is inside it?)." >&2
    echo "Leave that folder (cd ~), or see who uses it with: sudo fuser -vm $m; then run setup again." >&2
    exit 1
  fi
done
if vgs vgdata >/dev/null 2>&1; then
  vgchange -an vgdata
  vgremove -ff -y vgdata
fi
losetup -l -n -O NAME -j "$IMG" | xargs -r -n 1 losetup -d
rm -f "$IMG"
rm -rf "$ANSWERS" "$MNT"

# The pretend disk, attached at boot before /etc/fstab is mounted.
install -d -m 755 /var/lib/devlab /usr/local/sbin
install -m 755 files/devlab-vgdata-disk.sh /usr/local/sbin/devlab-vgdata-disk
install -m 644 files/devlab-vgdata-disk.service /etc/systemd/system/devlab-vgdata-disk.service
truncate -s 400M "$IMG"
LOOP=$(losetup --find --show "$IMG")
pvcreate -q -y "$LOOP"
vgcreate -q vgdata "$LOOP"
lvcreate -q -y -n app -L 200M vgdata
mkfs.ext4 -q -L app /dev/vgdata/app
install -d -m 755 "$MNT"
sed -i '\|[[:space:]]/srv/app[[:space:]]|d' /etc/fstab
echo "/dev/vgdata/app $MNT ext4 defaults,nofail,x-systemd.requires=devlab-vgdata-disk.service 0 0" \
  >>/etc/fstab
systemctl daemon-reload
systemctl enable devlab-vgdata-disk.service
systemctl start devlab-vgdata-disk.service
mount "$MNT"

# The app's data, version 1.4.2 (data schema 3).
install -d -m 755 "$MNT/data" "$MNT/config"
echo 1.4.2 >"$MNT/VERSION"
printf 'name=acme-orders\nschema=3\ncurrency=EUR\n' >"$MNT/config/app.conf"
awk -v seed="$RANDOM" 'BEGIN {
  srand(seed)
  split("Tashkent Samarkand Bukhara Namangan Andijan Fergana Nukus Termez", city, " ")
  print "id,name,email,city"
  for (i = 1; i <= 800; i++)
    printf "%d,customer-%04d,customer%04d@example.com,%s\n", i, i, i, city[int(rand() * 8) + 1]
}' >"$MNT/data/customers.csv"
awk -v seed="$RANDOM" 'BEGIN {
  srand(seed)
  print "id,name,stock,price"
  for (i = 1; i <= 40; i++)
    printf "%d,tea-%02d,%d,%.2f\n", i, i, int(rand() * 500), 2 + rand() * 30
}' >"$MNT/data/products.csv"
awk -v seed="$RANDOM" 'BEGIN {
  srand(seed)
  print "id,customer_id,product_id,total,qty,created_at"
  for (i = 1; i <= 60000; i++)
    printf "%d,%d,%d,%.2f,%d,2026-%02d-%02dT%02d:%02d:00Z\n", i, int(rand() * 800) + 1,
      int(rand() * 40) + 1, 2 + rand() * 90, int(rand() * 5) + 1, int(rand() * 11) + 1,
      int(rand() * 28) + 1, int(rand() * 24), int(rand() * 60)
}' >"$MNT/data/orders.csv"
(cd "$MNT" && sha256sum VERSION config/app.conf data/customers.csv data/orders.csv \
  data/products.csv >MANIFEST.sha256)
chown -R root:root "$MNT"
chmod -R a+rX,go-w "$MNT"

install -m 755 files/upgrade-app.sh /usr/local/bin/upgrade-app
install -m 755 files/app-selfcheck.sh /usr/local/bin/app-selfcheck

# Answers for the check: every file's SHA-256, and its inode number and change time (ctime). A
# merge brings back the very same files; copying them back from elsewhere makes new ones.
install -d -m 700 "$ANSWERS"
(cd "$MNT" && find . -path ./lost+found -prune -o -type f -print | sort | xargs sha256sum) \
  >"$ANSWERS/files.sha256"
(cd "$MNT" && find . -path ./lost+found -prune -o -type f -printf '%i %C@ %p\n' | sort -k 3) \
  >"$ANSWERS/files.stat"
chmod 600 "$ANSWERS"/*
sync

app-selfcheck
echo "Lab ready: $(lvs --noheadings -o lv_name,lv_size vgdata | xargs) in vgdata ($(vgs --noheadings -o vg_free vgdata | xargs) free), mounted at $MNT."
