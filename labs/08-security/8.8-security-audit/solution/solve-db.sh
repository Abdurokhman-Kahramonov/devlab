#!/usr/bin/env bash
# Lab 8.8 solution on db: PostgreSQL for web1 only, in the firewall and in pg_hba.conf (the new rule
# first, then the old one away, so the shop never loses its database), and a backup script that
# only root can change.
set -euo pipefail
# shellcheck source=/dev/null
source /opt/devlab/lib/postgres.sh
WEB1_IP=$(getent -s files ahostsv4 web1 | awk 'NR == 1 {print $1}')
ufw allow from "$WEB1_IP" to any port 5432 proto tcp
ufw delete allow 5432/tcp

HBA=$(devlab_pg_sql 'show hba_file')
sed -i 's|^host    all    all    0.0.0.0/0 .*|host    shop    shop    web1    scram-sha-256|' "$HBA"
systemctl reload postgresql

chmod 755 /usr/local/bin/shop-backup
