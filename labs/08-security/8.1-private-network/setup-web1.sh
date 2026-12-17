#!/usr/bin/env bash
# Lab 8.1 (web1): the shop as shop.service, using PostgreSQL on db over the shared network
# (db:5432). Its first start creates and fills the tables (Flyway). No WireGuard, no
# firewall. Safe to run more than once: a tunnel, firewall rules or unit drop-ins left from an
# earlier attempt are removed first.
set -euo pipefail
# shellcheck source=/dev/null
source /opt/devlab/lib/shop.sh

systemctl disable --now wg-quick@wg0 >/dev/null 2>&1 || true
ip link delete wg0 >/dev/null 2>&1 || true
if dpkg -s wireguard-tools >/dev/null 2>&1; then
  echo "Removing WireGuard left from an earlier attempt..."
  DEBIAN_FRONTEND=noninteractive apt-get purge -y -q -o DPkg::Lock::Timeout=300 wireguard-tools
fi
rm -rf /etc/wireguard /etc/systemd/system/wg-quick@*.d
ufw --force reset >/dev/null
ufw disable >/dev/null

devlab_install_shop
echo "Installing the PostgreSQL client (psql)..."
devlab_apt_install postgresql-client

systemctl stop shop >/dev/null 2>&1 || true
install -d -o root -g shop -m 750 /etc/shop
install -o root -g shop -m 640 files/shop.env /etc/shop/shop.env
rm -rf /etc/systemd/system/shop.service.d
install -m 644 files/shop.service /etc/systemd/system/shop.service
systemctl daemon-reload
systemctl enable shop
systemctl reset-failed shop 2>/dev/null || true
systemctl restart shop
echo "Waiting for the shop (the first start creates its tables)..."
ready() {
  curl -fs -m 5 http://localhost:8080/actuator/health/readiness | jq -e '.status == "UP"' >/dev/null 2>&1
}
for _ in $(seq 300); do
  ready && break
  sleep 1
done
if ! ready; then
  echo "The shop on web1 didn't get ready in 5 minutes (journalctl -u shop)." >&2
  exit 1
fi
echo "web1: the shop runs and uses PostgreSQL on db over the shared network."
