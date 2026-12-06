#!/usr/bin/env bash
# Lab 1.8 (lab1): inventory on :8081, a mystery "legacy-agent" on :9090, firewall off.
# Safe to run more than once.
set -euo pipefail

if ! command -v ufw >/dev/null; then
  apt-get update -q -o DPkg::Lock::Timeout=300
  DEBIAN_FRONTEND=noninteractive apt-get install -y -q -o DPkg::Lock::Timeout=300 ufw
fi
mkdir -p /srv/inventory /srv/legacy
echo '{"items": 42, "status": "ok"}' > /srv/inventory/index.html
echo 'legacy agent v0.3' > /srv/legacy/index.html
# A symlink named legacy-agent: the kernel names the process after it, and Python still finds
# its standard library through the link.
ln -sfn "$(readlink -f /usr/bin/python3)" /usr/local/bin/legacy-agent
install -m 644 files/inventory.service files/legacy-agent.service /etc/systemd/system/
systemctl daemon-reload
systemctl enable --now inventory.service legacy-agent.service
systemctl restart inventory.service legacy-agent.service

ufw --force reset >/dev/null
ufw disable >/dev/null
rm -f /etc/ufw/*.rules.[0-9]* /etc/ufw/*.rules.*-[0-9]*
rm -rf /home/learner/answers
install -d -o learner -g learner -m 755 /home/learner/answers

for _ in $(seq 30); do
  if ss -ltn | grep -q ':8081 ' && ss -ltn | grep -q ':9090 '; then
    echo "Lab ready: two services are listening, the firewall is off."
    exit 0
  fi
  sleep 1
done
echo "The lab services did not start." >&2
exit 1
