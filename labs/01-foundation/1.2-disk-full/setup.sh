#!/usr/bin/env bash
# Lab 1.2: a small separate disk (/data, a 300 MB loop-mounted ext4 image) filled to 100% by a
# forgotten backup in a hidden folder. Filling a separate disk never breaks the VM itself.
# Safe to run more than once: the disk is rebuilt from scratch.
set -euo pipefail

SECRET=/var/lib/devlab/1.2-disk-full
IMG=/var/lib/devlab/data.img
install -d -m 700 "$SECRET"

if mountpoint -q /data; then
  umount /data
fi
rm -f "$IMG"
truncate -s 300M "$IMG"
mkfs.ext4 -q -F -L devlab-data "$IMG"
mkdir -p /data
mount -o loop "$IMG" /data
if ! grep -q "^$IMG " /etc/fstab; then
  echo "$IMG /data ext4 loop,nofail 0 2" >> /etc/fstab
fi

mkdir -p /data/app/logs /data/uploads /data/.cache/tmp-restore
# The current log: must survive.
for i in $(seq 1 3000); do
  echo "2026-12-0$((i % 7 + 1))T10:$((i % 60)):00Z INFO order $i placed total_cents=$((i * 37 % 5000))"
done > /data/app/logs/app.log
# Old rotated logs: may go.
for n in 1 2 3 4 5; do
  head -c 8M /dev/urandom | base64 > "/data/app/logs/app.log.$n"
done
# Customer uploads: must survive.
for n in $(seq 1 12); do
  head -c 300K /dev/urandom > "/data/uploads/invoice-$n.pdf"
done
(cd /data/uploads && sha256sum ./*) > "$SECRET/uploads.sha256"
sha256sum /data/app/logs/app.log > "$SECRET/app-log.sha256"

# The culprit: a forgotten backup that takes all the remaining space.
backup=/data/.cache/tmp-restore/full-backup-2025-01-31.tar
avail_kb=$(df --output=avail -k /data | tail -n 1 | tr -dc '0-9')
fallocate -l "$(( (avail_kb - 256) * 1024 ))" "$backup"
echo "$backup" > "$SECRET/backup-path"

chown -R root:root /data
chmod -R a+rX /data
echo "Lab ready: $(df -h --output=pcent /data | tail -n 1 | tr -d ' ') of /data is used."
