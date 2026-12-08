#!/usr/bin/env bash
# Lab 2.10 (lb): nginx with only its stock site, no load balancing yet, and no firewall rules left
# from a check that was stopped before its trap ran. Safe to run more than once.
set -euo pipefail
# shellcheck source=/dev/null
source /opt/devlab/lib/apt.sh

# Rules the check adds carry this comment; a check killed halfway (timeout, lost SSH) can leave one.
TAG=devlab-2.10-check
# Deleted by number: `iptables -S` prints the comment in quotes, which then don't match on -D.
for _ in $(seq 20); do
  num=$(iptables -w 5 -L OUTPUT -n --line-numbers 2>/dev/null |
    awk -v tag="/* $TAG */" 'index($0, tag) { print $1; exit }' || true)
  [ -n "$num" ] || break
  iptables -w 5 -D OUTPUT "$num"
done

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
nginx -t
systemctl enable nginx
systemctl restart nginx

for _ in $(seq 20); do
  if curl -fs -m 5 http://127.0.0.1/ | grep -q "Welcome to nginx"; then
    echo "Lab ready on lb: nginx shows its stock page; web1 and web2 are not behind it yet."
    exit 0
  fi
  sleep 1
done
echo "nginx does not serve its stock page." >&2
exit 1
