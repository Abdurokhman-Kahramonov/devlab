#!/usr/bin/env bash
# Lab 2.12 solution on web1: remove the memory cap and restart the shop. It gets ready once db
# listens on the network again (solve-db.sh runs next; systemd keeps restarting it until then).
set -euo pipefail
rm -f /etc/systemd/system/shop.service.d/memory.conf
systemctl daemon-reload
systemctl restart shop
