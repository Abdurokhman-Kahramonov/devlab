#!/usr/bin/env bash
set -euo pipefail
# shellcheck source=/dev/null
source /opt/devlab/lib/shop.sh

sed -i '/^Environment=DB_/d' /etc/systemd/system/shop.service
systemctl daemon-reload
systemctl restart shop
devlab_wait_shop 120
