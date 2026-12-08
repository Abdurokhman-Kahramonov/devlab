#!/usr/bin/env bash
# Lab 2.4 (web1): go-hello in /opt/go-hello and py-hello in /opt/py-hello (Flask + gunicorn from
# Ubuntu's archive), not running and without units; nginx with only its stock site. Safe to run
# more than once.
set -euo pipefail
# shellcheck source=/dev/null
source /opt/devlab/lib/apps.sh

# Start/Reset restore the clean snapshot first, so the clean-up below only matters when setup runs
# again on a VM where the learner already worked: no units, no drop-ins, no app started by hand.
for unit in go-hello py-hello; do
  systemctl disable --now "$unit.service" >/dev/null 2>&1 || true
  rm -rf "/etc/systemd/system/$unit.service" "/etc/systemd/system/$unit.service.d"
done
systemctl daemon-reload
systemctl reset-failed go-hello.service py-hello.service >/dev/null 2>&1 || true
pkill -x go-hello || true
pkill -f '[g]unicorn' || true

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

echo "Installing go-hello and py-hello (Flask, gunicorn)..."
devlab_install_go_hello /opt/go-hello
devlab_install_py_hello /opt/py-hello

echo "Lab ready: /opt/go-hello/go-hello, /opt/py-hello/app.py, nginx with its stock site."
