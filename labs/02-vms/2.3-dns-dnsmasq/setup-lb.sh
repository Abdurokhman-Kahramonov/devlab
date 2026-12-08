#!/usr/bin/env bash
# Lab 2.3 (lb): nginx with a small "lb" page, systemd-resolved as Ubuntu ships it, dnsmasq not
# installed (it is in the apt cache, so the learner's `apt install dnsmasq` is fast). Safe to run
# more than once.
set -euo pipefail
# shellcheck source=/dev/null
source /opt/devlab/lib/apt.sh
# shellcheck source=/dev/null
source files/reset-resolver.sh

# Start/Reset restore the clean snapshot first (no dnsmasq, no nginx), so the purges only matter
# when setup runs again on a VM where they were already installed and maybe changed.
if dpkg -s dnsmasq >/dev/null 2>&1 || test -e /etc/dnsmasq.d; then
  echo "Removing dnsmasq left from an earlier attempt..."
  systemctl disable --now dnsmasq >/dev/null 2>&1 || true
  # set -e stops setup here if the purge fails, so the files below are only removed once the
  # package is gone (as for nginx below).
  DEBIAN_FRONTEND=noninteractive apt-get purge -y -q -o DPkg::Lock::Timeout=300 --autoremove \
    dnsmasq
  rm -rf /etc/dnsmasq.d /etc/dnsmasq.conf /etc/default/dnsmasq
fi
# A dnsmasq started by hand (outside systemd) would still hold port 53.
pkill -x dnsmasq || true

devlab_reset_resolver
devlab_reset_hosts_file

if dpkg -s nginx-common >/dev/null 2>&1; then
  echo "Removing nginx left from an earlier attempt..."
  DEBIAN_FRONTEND=noninteractive apt-get purge -y -q -o DPkg::Lock::Timeout=300 --autoremove \
    nginx nginx-common
  rm -rf /etc/nginx /var/www/html
fi
echo "Installing nginx..."
devlab_apt_install nginx
# The stock site serves index.html before its own welcome page.
install -m 644 files/index.html /var/www/html/index.html
nginx -t
systemctl enable nginx
systemctl restart nginx

for _ in $(seq 20); do
  if curl -fs -m 5 http://localhost/ | grep -q "lb: the front door"; then
    echo "Lab ready on lb: nginx serves the lb page, dnsmasq is not installed."
    exit 0
  fi
  sleep 1
done
echo "nginx does not serve the lb page." >&2
exit 1
