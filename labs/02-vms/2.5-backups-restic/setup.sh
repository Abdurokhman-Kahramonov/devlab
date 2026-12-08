#!/usr/bin/env bash
# Lab 2.5 (web1): the app's data in /srv/appdata; a separate 500 MB "backup disk" at /backup (an
# ext4 image file, loop-mounted from /etc/fstab, so it comes back after a reboot); an old restic
# repository /backup/old-repo (password in /root/old-repo-password) with three snapshots from the
# old server: a draft of contracts/2025-annual.pdf, the signed version, and one taken after the file
# was deleted. The file is missing on disk. restic itself is not installed (it is in the apt cache,
# so the learner's `apt install restic` is fast). Safe to run more than once.
set -euo pipefail
# shellcheck source=/dev/null
source /opt/devlab/lib/apt.sh

LAB=2.5-backups-restic
ANSWERS=/var/lib/devlab/$LAB
IMG=/var/lib/devlab/backup-disk.img
DATA=/srv/appdata
OLDPW=/root/old-repo-password

# Start/Reset restore the clean snapshot first, so the clean-up below only matters when setup runs
# again on a VM where the learner already worked: no script, no password file, no cron job.
rm -f /usr/local/bin/backup.sh /root/.restic-password
crontab -u root -r 2>/dev/null || true
crontab -u learner -r 2>/dev/null || true
{ grep -lsE 'backup\.sh|restic' /etc/cron.d/* || true; } | xargs -r rm -f
sed -i '/backup\.sh/d' /etc/crontab
rm -rf /root/.cache/restic /home/learner/.cache/restic

# The backup disk, rebuilt from scratch. A lazy unmount, so a shell left in /backup can't stop it.
if mountpoint -q /backup; then
  umount -l /backup
fi
rm -f "$IMG"
install -d -m 755 /var/lib/devlab
truncate -s 500M "$IMG"
mkfs.ext4 -q -F -L backup "$IMG"
install -d -m 755 /backup
sed -i '\|[[:space:]]/backup[[:space:]]|d' /etc/fstab
echo "$IMG /backup ext4 loop,nofail 0 0" >>/etc/fstab
systemctl daemon-reload
mount /backup
install -m 644 files/README.txt /backup/README.txt

# The app's data as it was on the old server in December.
rm -rf "$DATA"
install -d -m 755 "$DATA" "$DATA/config" "$DATA/contracts" "$DATA/db" "$DATA/uploads"
make_pdf() { # FILE TITLE STATUS
  {
    printf '%%PDF-1.4\n%% %s\n%% Status: %s\n' "$2" "$3"
    head -c 180K /dev/urandom
    printf '\n%%%%EOF\n'
  } >"$1"
}
printf 'APP_NAME=acme-orders\nAPP_ENV=production\nDB_FILE=/srv/appdata/db/orders.sqlite\n' \
  >"$DATA/config/app.env"
make_pdf "$DATA/contracts/2024-annual.pdf" "Acme Tea Co. annual supply contract 2024" "signed"
make_pdf "$DATA/contracts/2025-annual.pdf" "Acme Tea Co. annual supply contract 2025" "DRAFT"
head -c 1200K /dev/urandom >"$DATA/db/orders.sqlite"
for n in 1 2 3 4; do head -c 90K /dev/urandom >"$DATA/uploads/photo-$n.jpg"; done
DRAFT=$(sha256sum "$DATA/contracts/2025-annual.pdf" | cut -d' ' -f1)

# restic only for building the old repository; the learner installs it again.
echo "Installing restic to build the old repository..."
devlab_apt_install restic
head -c 18 /dev/urandom | base64 | tr -d '/+=' >"$OLDPW"
chmod 600 "$OLDPW"
old() { restic -q --no-cache -r /backup/old-repo --password-file "$OLDPW" "$@"; }
old init
old backup --host web1 --time "2025-12-10 02:30:00" "$DATA"

# January: the contract was signed; more uploads.
make_pdf "$DATA/contracts/2025-annual.pdf" "Acme Tea Co. annual supply contract 2025" "signed"
for n in 5 6; do head -c 90K /dev/urandom >"$DATA/uploads/photo-$n.jpg"; done
head -c 200K /dev/urandom >>"$DATA/db/orders.sqlite"
old backup --host web1 --time "2026-01-15 02:30:00" "$DATA"
SIGNED=$(sha256sum "$DATA/contracts/2025-annual.pdf" | cut -d' ' -f1)

# February: someone "tidied up" the contracts folder; the last backup the old job made.
rm "$DATA/contracts/2025-annual.pdf"
make_pdf "$DATA/contracts/2026-q1-addendum.pdf" "Acme Tea Co. addendum Q1 2026" "signed"
old backup --host web1 --time "2026-02-02 02:30:00" "$DATA"

# Since then: no backups, but new data.
for n in 7 8; do head -c 90K /dev/urandom >"$DATA/uploads/photo-$n.jpg"; done
head -c 300K /dev/urandom >>"$DATA/db/orders.sqlite"

DEBIAN_FRONTEND=noninteractive apt-get purge -y -q -o DPkg::Lock::Timeout=300 restic
rm -rf /root/.cache/restic

# Answers for the check: the signed contract's SHA-256 (and the draft's, to explain a wrong one).
rm -rf "$ANSWERS"
install -d -m 700 "$ANSWERS"
echo "$SIGNED" >"$ANSWERS/contract-signed.sha256"
echo "$DRAFT" >"$ANSWERS/contract-draft.sha256"
chmod 600 "$ANSWERS"/*

echo "Lab ready: data in $DATA, backup disk at /backup ($(df -h --output=size /backup | tail -n 1 | tr -d ' ')), old repository /backup/old-repo, restic not installed."
