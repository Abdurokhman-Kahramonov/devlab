#!/usr/bin/env bash
# Lab 7.7 solution. As root where the learner would use sudo.
set -euo pipefail

sed -i '/192\.0\.2\.20/d' /etc/nginx/sites-available/shop
nginx -t
systemctl reload nginx

sed -i 's/^OnCalendar=.*/OnCalendar=*-*-* 03:00:00/' /etc/systemd/system/nightly-report.timer
systemctl daemon-reload
systemctl restart nightly-report.timer

(cd / && runuser -u postgres -- psql -X -d shop -c 'create index if not exists stock_log_last on stock_log (product_id, id)')

cat >/home/learner/answers/report.txt <<'REPORT'
cause: nginx still sent every second request to shop2 (192.0.2.20), which is gone
proof: {app="nginx-errors"} |= "timed out"

cause: the nightly-report ran every minute and locked the products
proof: {app="nightly-report"} |= "started"

cause: no index on stock_log, so every order read six million rows
proof: {app="postgres"} |= "Seq Scan on stock_log"
REPORT
