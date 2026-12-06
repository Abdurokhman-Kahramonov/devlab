#!/usr/bin/env bash
set -euo pipefail
# shellcheck source=/dev/null
source /opt/devlab/lib/shop.sh

cat > /etc/systemd/system/shop.service <<'UNIT'
[Unit]
Description=devlab shop
After=network.target

[Service]
User=shop
ExecStart=/usr/bin/java -jar /opt/shop/shop.jar
Restart=always

[Install]
WantedBy=multi-user.target
UNIT
systemctl daemon-reload
systemctl enable --now shop
devlab_wait_shop 120
