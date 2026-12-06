#!/usr/bin/env bash
# Lab 1.6: Java + shop.jar + user "shop" installed; no shop.service yet. Safe to run more than once.
set -euo pipefail
# shellcheck source=/dev/null
source /opt/devlab/lib/shop.sh

devlab_install_shop
if systemctl list-unit-files shop.service >/dev/null 2>&1; then
  systemctl disable --now shop.service 2>/dev/null || true
fi
rm -f /etc/systemd/system/shop.service
systemctl daemon-reload
echo "Lab ready: $(java -version 2>&1 | head -n 1), shop.jar in /opt/shop."
