#!/usr/bin/env bash
# Lab 1.5: sample data in ~/data, no backup.sh yet. Safe to run more than once.
set -euo pipefail

H=/home/learner
rm -rf "$H/data" "$H/backups" "$H/backup.sh"
mkdir -p "$H/data/config" "$H/data/photos"
printf 'Remember to water the plants.\n' > "$H/data/notes.txt"
printf 'port=8080\nmode=production\n' > "$H/data/config/app.conf"
for i in 1 2 3; do
  head -c 50K /dev/urandom > "$H/data/photos/photo-$i.jpg"
done
chown -R learner:learner "$H/data"
echo "Lab ready: sample data is in ~/data."
