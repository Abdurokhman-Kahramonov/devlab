#!/usr/bin/env bash
# Lab 2.12 (web1), the fault: a drop-in caps the shop's memory at 64 MB, far below what the JVM
# needs, so it is killed or dies at every start and systemd starts it again every 10 s.
set -euo pipefail

install -d -m 755 /etc/systemd/system/shop.service.d
install -m 644 files/memory.conf /etc/systemd/system/shop.service.d/memory.conf
systemctl daemon-reload
systemctl restart shop
# Make sure the fault shows: the shop must not get ready under the cap.
for _ in $(seq 90); do
  if [ "$(systemctl show -p NRestarts --value shop)" -ge 1 ]; then
    echo "Lab ready on web1 (and something is wrong)."
    exit 0
  fi
  sleep 1
done
echo "The shop did not fail under the memory cap within 90 s." >&2
exit 1
