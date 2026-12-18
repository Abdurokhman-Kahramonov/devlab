#!/usr/bin/env bash
# Lab 8.2 solution on web1: the answers, every leftover closed at the source (two stopped and
# disabled, Redis bound to localhost), and fail2ban's sshd jail with 3 tries in 10 minutes, a ban of
# 1 hour, and devlab's address (where this SSH session comes from) in ignoreip.
set -euo pipefail
# shellcheck source=/dev/null
source /opt/devlab/lib/apt.sh

STATE=/var/lib/devlab/8.2-attack-surface
while read -r kind port; do
  case "$kind" in
    redis) echo "$port redis-server (Redis, no password)" ;;
    actuator) echo "$port java: the shop's staging copy, Spring Boot Actuator" ;;
    jdwp) echo "$port java: JDWP, the Java debug port of shop-staging" ;;
    http.server) echo "$port python3 -m http.server sharing /srv/backups" ;;
  esac
done <"$STATE/ports" >/home/learner/answers/ports.txt
chown learner:learner /home/learner/answers/ports.txt

systemctl disable --now shop-staging share-backups
sed -i 's/^bind .*/bind 127.0.0.1 -::1/; s/^protected-mode .*/protected-mode yes/' /etc/redis/redis.conf
systemctl restart redis-server

devlab_apt_install fail2ban
DEVLAB_IP=${SSH_CONNECTION%% *}
cat >/etc/fail2ban/jail.d/sshd.local <<JAIL
[sshd]
enabled = true
maxretry = 3
findtime = 10m
bantime = 1h
ignoreip = 127.0.0.1/8 ::1 $DEVLAB_IP
JAIL
systemctl enable fail2ban
systemctl restart fail2ban
for _ in $(seq 30); do
  fail2ban-client status sshd >/dev/null 2>&1 && exit 0
  sleep 1
done
echo "fail2ban's sshd jail didn't start" >&2
exit 1
