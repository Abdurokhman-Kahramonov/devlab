#!/usr/bin/env bash
# Lab 2.10 (web1 and web2, the same script): go-hello in /opt/go-hello as go-hello.service on port
# 8080, every interface (lb reaches it over the lab network). It answers with the machine's name.
# On web1 the service is enabled and running; on web2 it is installed but not enabled and stopped
# (switching it on is part of the task). Safe to run more than once.
set -euo pipefail
# shellcheck source=/dev/null
source /opt/devlab/lib/apps.sh

ME=$(hostname)

# Start/Reset restore the clean snapshot first, so this only matters when setup runs again on a VM
# where the learner already worked.
systemctl disable --now go-hello.service >/dev/null 2>&1 || true
rm -rf /etc/systemd/system/go-hello.service.d
systemctl reset-failed go-hello.service >/dev/null 2>&1 || true
pkill -x go-hello || true

echo "Installing go-hello..."
devlab_install_go_hello /opt/go-hello
cat >/etc/systemd/system/go-hello.service <<'UNIT'
[Unit]
Description=go-hello demo app (answers with this machine's name)
After=network-online.target
Wants=network-online.target

[Service]
Environment=PORT=8080
ExecStart=/opt/go-hello/go-hello
DynamicUser=yes
Restart=on-failure
RestartSec=1

[Install]
WantedBy=multi-user.target
UNIT
chmod 644 /etc/systemd/system/go-hello.service
systemctl daemon-reload

if [ "$ME" = web2 ]; then
  echo "Lab ready on web2: go-hello.service is installed, but not enabled and not running."
  exit 0
fi

systemctl enable --now go-hello.service
for _ in $(seq 30); do
  if curl -fs -m 2 http://127.0.0.1:8080/ | grep -q "^Hello from go-hello on $ME"; then
    echo "Lab ready on $ME: go-hello.service answers on port 8080."
    exit 0
  fi
  sleep 1
done
echo "go-hello does not answer on $ME:8080." >&2
exit 1
