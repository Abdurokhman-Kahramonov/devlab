#!/usr/bin/env bash
# Lab 8.8 solution on lb: sshd back to login with a key only, without the legacy drop-in, and the
# report. solve-web1.sh and solve-db.sh do the rest.
set -euo pipefail
rm -f /etc/ssh/sshd_config.d/10-legacy.conf
cat >/etc/ssh/sshd_config.d/00-hardening.conf <<'CONF'
PasswordAuthentication no
KbdInteractiveAuthentication no
PermitRootLogin prohibit-password
CONF
sshd -t
systemctl restart ssh

cat >/home/learner/audit.md <<'REPORT'
# Security audit of the shop

1. lb, SSH: a legacy drop-in allowed password logins. Risk: bots guess passwords all day.
   Fix: removed it, login with a key only.
2. web1, root: Kevin's key still worked. Risk: he, or whoever has his laptop, is root.
   Fix: removed his key from authorized_keys.
3. web1, files: shop.env and an old copy were readable by everybody. Risk: any user or broken
   program on web1 gets the database password. Fix: only root and shop read it, old copy deleted.
4. web1, Actuator: /actuator/env and /actuator/heapdump open through lb. Risk: every visitor gets
   the database password and customers' data. Fix: removed the debug drop-in of the shop.
5. db, firewall: PostgreSQL's port open to everybody. Risk: guessed passwords, bugs in PostgreSQL.
   Fix: ufw and pg_hba.conf let only web1 in.
6. db, cron: root ran a backup script that everybody could change. Risk: any user becomes root.
   Fix: only root can change it.

Next: change the database password, because everybody could read it.
Accepted: root login by key for devlab.
REPORT
chown learner:learner /home/learner/audit.md
