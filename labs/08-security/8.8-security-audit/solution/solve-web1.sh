#!/usr/bin/env bash
# Lab 8.8 solution on web1: the stranger's key out of root's authorized_keys (devlab's stays), the
# shop's settings for root and shop only, the old copy deleted, and Actuator's debug drop-in gone.
set -euo pipefail
sed -i '/ kevin@old-laptop$/d' /root/.ssh/authorized_keys
chmod 640 /etc/shop/shop.env
rm -f /var/backups/shop.env.old
rm -f /etc/systemd/system/shop.service.d/debug.conf
systemctl daemon-reload
systemctl restart shop
for _ in $(seq 180); do
  if curl -fs -m 5 http://localhost:8080/actuator/health/readiness | jq -e '.status == "UP"' >/dev/null 2>&1; then
    exit 0
  fi
  sleep 1
done
echo "The shop didn't get ready." >&2
exit 1
