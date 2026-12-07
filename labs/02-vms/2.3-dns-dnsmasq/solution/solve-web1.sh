#!/usr/bin/env bash
# Runs on web1 after solve.sh: send lab.internal questions to lb's dnsmasq.
set -euo pipefail

LB_IP=$(getent hosts lb | awk '{print $1; exit}')
install -d -m 755 /etc/systemd/resolved.conf.d
printf '[Resolve]\nDNS=%s\nDomains=~lab.internal\n' "$LB_IP" \
  >/etc/systemd/resolved.conf.d/lab-internal.conf
systemctl restart systemd-resolved
