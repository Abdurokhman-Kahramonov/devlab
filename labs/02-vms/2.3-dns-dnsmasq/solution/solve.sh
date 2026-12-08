#!/usr/bin/env bash
# Runs on lb first (the lab's first VM); solve-web1.sh then points web1 at it.
set -euo pipefail

# The service fails to start right after the install (port 53 is taken); that's expected here.
DEBIAN_FRONTEND=noninteractive apt-get install -y -q -o DPkg::Lock::Timeout=300 dnsmasq

cat >/etc/dnsmasq.d/lab-internal.conf <<'CONF'
# Names from /etc/hosts, also as NAME.lab.internal; never ask another server about lab.internal.
domain=lab.internal
expand-hosts
local=/lab.internal/
# The alias.
cname=shop.lab.internal,lb.lab.internal
# Listen on each of lb's addresses separately instead of "every address": systemd-resolved keeps
# 127.0.0.53:53 and dnsmasq takes 127.0.0.1:53 and lb's network address. bind-dynamic (not
# bind-interfaces) also picks up an address that appears after dnsmasq started, as after a boot.
bind-dynamic
CONF

systemctl enable dnsmasq
systemctl restart dnsmasq
