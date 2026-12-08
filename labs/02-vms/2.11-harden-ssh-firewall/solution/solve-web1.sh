#!/usr/bin/env bash
# Lab 2.11 solution on web1 (solve-web2.sh is the same): hardened sshd settings, then ufw with SSH
# for everyone and go-hello's port only for lb.
set -euo pipefail

cat >/etc/ssh/sshd_config.d/00-hardening.conf <<'CONF'
PasswordAuthentication no
KbdInteractiveAuthentication no
PermitRootLogin prohibit-password
X11Forwarding no
MaxAuthTries 3
CONF
sshd -t
systemctl restart ssh

LB_IP=$(getent ahostsv4 lb | awk '{ print $1; exit }')
ufw default deny incoming
ufw default allow outgoing
ufw allow 22/tcp
ufw allow from "$LB_IP" to any port 8080 proto tcp
ufw --force enable
ufw status verbose
