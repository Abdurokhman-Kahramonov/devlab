#!/usr/bin/env bash
# Lab 1.7 (break-fix): shop.service points the app at a PostgreSQL server that doesn't exist, so it
# crash-loops; the logs say "Connection refused". Safe to run more than once.
set -euo pipefail
# shellcheck source=/dev/null
source /opt/devlab/lib/shop.sh

devlab_install_shop
cat > /etc/systemd/system/shop.service <<'UNIT'
[Unit]
Description=devlab shop
After=network.target

[Service]
User=shop
Environment=LOG_FORMAT=plain
Environment=DB_URL=jdbc:postgresql://localhost:5432/shop
Environment=DB_USER=shop
Environment=DB_PASSWORD=changeme
ExecStart=/usr/bin/java -jar /opt/shop/shop.jar
Restart=on-failure
RestartSec=5

[Install]
WantedBy=multi-user.target
UNIT
install -d -m 700 /var/lib/devlab/1.7-journalctl-fix
sha256sum /opt/shop/shop.jar > /var/lib/devlab/1.7-journalctl-fix/shop.sha256
systemctl daemon-reload
systemctl enable shop
systemctl restart shop
echo "Lab ready: shop.service is installed (and broken)."
