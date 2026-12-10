#!/usr/bin/env bash
# Lab 2.12 (lb), part 3: nginx in front of the shop on port 80. Setup first tests the whole path
# (products through lb) and remembers that answer, then leaves lb the way a half-done edit at
# 2 am left it: a missing semicolon, and the upstream pointing to a port where nothing listens. The
# edit was applied with a restart, which failed, so nginx is down. Safe to run more than once.
set -euo pipefail
# shellcheck source=/dev/null
source /opt/devlab/lib/apt.sh

LAB=2.12-site-down-3am
STATE=/var/lib/devlab/$LAB
SITE=/etc/nginx/sites-available/shop

if dpkg -s nginx-common >/dev/null 2>&1; then
  echo "Removing nginx left from an earlier attempt..."
  systemctl stop nginx >/dev/null 2>&1 || true
  DEBIAN_FRONTEND=noninteractive apt-get purge -y -q -o DPkg::Lock::Timeout=300 --autoremove \
    nginx nginx-common
  rm -rf /etc/nginx /var/www/html
fi
rm -rf "$STATE"
install -d -m 700 "$STATE"
echo "Installing nginx..."
devlab_apt_install nginx
install -m 644 files/shop-site.conf "$SITE"
rm -f /etc/nginx/sites-enabled/default
ln -sfn "$SITE" /etc/nginx/sites-enabled/shop
nginx -t
systemctl enable nginx
systemctl restart nginx

# The working answer, to compare with after the fix.
for _ in $(seq 30); do
  if curl -fs -m 5 http://127.0.0.1/api/products -o "$STATE/products.json" &&
    grep -q 'Pager holster' "$STATE/products.json"; then
    break
  fi
  sleep 1
done
if ! grep -qs 'Pager holster' "$STATE/products.json"; then
  echo "The shop's products don't come through nginx on lb (http://127.0.0.1/api/products)." >&2
  exit 1
fi
sha256sum <"$STATE/products.json" | cut -d' ' -f1 >"$STATE/products.sha256"
chmod 600 "$STATE"/*
echo "lb: the shop answers through nginx; $(jq length "$STATE/products.json") products."

# 2 am: the edit.
install -m 644 files/shop-site-edited.conf "$SITE"
systemctl restart nginx >/dev/null 2>&1 || true
if systemctl is-active --quiet nginx; then
  echo "nginx still runs after the broken edit." >&2
  exit 1
fi
echo "Lab ready on lb (and something is wrong)."
