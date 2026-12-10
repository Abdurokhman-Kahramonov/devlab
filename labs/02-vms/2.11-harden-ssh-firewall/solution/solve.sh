#!/usr/bin/env bash
# Lab 2.11 solution on lb: hardened sshd settings in a drop-in that sshd reads before the legacy
# one (sshd keeps the first value it reads), then ufw: SSH and the site for everyone, nothing else.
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

ufw default deny incoming
ufw default allow outgoing
ufw allow 22/tcp
ufw allow 80/tcp
ufw --force enable
ufw status verbose
