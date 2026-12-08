#!/usr/bin/env bash
# Lab 2.7 (web1): shop.service set up for PostgreSQL on db (/etc/shop/shop.env), which doesn't exist
# yet, so the shop fails at start, retries a few times and gives up (StartLimitBurst in the unit).
# psql (postgresql-client) is installed. Safe to run more than once.
set -euo pipefail
# shellcheck source=/dev/null
source /opt/devlab/lib/shop.sh

devlab_install_shop
echo "Installing the PostgreSQL client (psql)..."
devlab_apt_install postgresql-client

install -d -o root -g shop -m 750 /etc/shop
install -o root -g shop -m 640 files/shop.env /etc/shop/shop.env
rm -rf /etc/systemd/system/shop.service.d
install -m 644 files/shop.service /etc/systemd/system/shop.service
systemctl daemon-reload
systemctl enable shop
systemctl reset-failed shop 2>/dev/null || true
systemctl restart shop
echo "Lab ready on web1: shop.service starts, but can't reach its database on db yet."
