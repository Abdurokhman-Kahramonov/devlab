#!/usr/bin/env bash
# The nightly backup of the shop's database. /etc/cron.d/shop-backup starts it as root at 02:30.
set -euo pipefail
umask 077
cd /
DIR=/var/backups/shop
OUT=$DIR/shop-$(date +%F-%H%M%S).sql.gz
/usr/sbin/runuser -u postgres -- pg_dump shop | gzip >"$OUT"
find "$DIR" -name 'shop-*.sql.gz' -mtime +14 -delete
