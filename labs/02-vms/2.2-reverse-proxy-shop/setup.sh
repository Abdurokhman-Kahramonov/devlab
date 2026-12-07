#!/usr/bin/env bash
# Lab 2.2 (web1): shop.service listening on every address at :8080, nginx with only its stock site,
# a maintenance page in ~/maintenance.html. Safe to run more than once.
set -euo pipefail
# shellcheck source=/dev/null
source /opt/devlab/lib/shop.sh

devlab_install_shop

# nginx exactly as the package installs it: only the stock site, no extra sites or conf.d files.
# Start/Reset restore the clean snapshot first (no nginx), so the purge only matters when setup
# runs again on a VM where nginx was already installed and maybe changed.
if dpkg -s nginx-common >/dev/null 2>&1; then
  echo "Removing nginx left from an earlier attempt..."
  DEBIAN_FRONTEND=noninteractive apt-get purge -y -q -o DPkg::Lock::Timeout=300 --autoremove \
    nginx nginx-common
  rm -rf /etc/nginx /var/www/html
fi
echo "Installing nginx..."
devlab_apt_install nginx

# The shop as the previous admin left it: no drop-ins, so it listens on all addresses.
rm -rf /etc/systemd/system/shop.service.d
install -m 644 files/shop.service /etc/systemd/system/shop.service
systemctl daemon-reload
systemctl enable shop
systemctl restart shop

nginx -t
systemctl enable nginx
systemctl restart nginx

install -o learner -g learner -m 644 files/maintenance.html /home/learner/maintenance.html

echo "Waiting for the shop to start (up to 3 minutes)..."
if ! devlab_wait_shop 180; then
  echo "The shop did not start:" >&2
  journalctl -u shop -n 30 --no-pager >&2
  exit 1
fi
echo "Lab ready: shop.service on :8080 (all addresses), nginx with its stock site on :80."
