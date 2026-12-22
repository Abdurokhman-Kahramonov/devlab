#!/usr/bin/env bash
# Lab 8.8 (db), part 1 of the working shop: PostgreSQL with the role and database shop. The role has
# no password yet: for a moment, web1 alone may log in as shop without one, to the empty database
# postgres, and sets a random one (setup-web1.sh); finish-db.sh removes that rule again.
# db's two weaknesses are here already: the firewall and pg_hba.conf let everybody ask PostgreSQL,
# and the nightly backup that root's cron job runs is a file that everybody can change. On purpose,
# and fine: an exporter for the monitoring on 127.0.0.1.
# Safe to run more than once: what an earlier attempt left is removed first, with its data.
set -euo pipefail
# shellcheck source=/dev/null
source /opt/devlab/lib/postgres.sh
# shellcheck source=/dev/null
source files/audit-lib.sh

# --- leftovers of an earlier attempt -------------------------------------------------------------
systemctl disable --now wg-quick@wg0 >/dev/null 2>&1 || true
ip link delete wg0 >/dev/null 2>&1 || true
systemctl disable --now db-exporter >/dev/null 2>&1 || true
devlab_pg_purge
rm -rf /etc/systemd/system/postgresql.service.d /etc/systemd/system/postgresql@*.service.d \
  /etc/systemd/system/db-exporter.service.d /etc/cron.d/shop-backup /usr/local/bin/shop-backup \
  /var/backups/shop "$AUDIT_STATE"
systemctl daemon-reload
install -d -m 700 "$AUDIT_STATE"
audit_note_keys

# --- the firewall: SSH stays open all the time (devlab comes in there) ----------------------------
ufw --force reset >/dev/null
ufw default deny incoming >/dev/null
ufw default allow outgoing >/dev/null
ufw allow 22/tcp >/dev/null
ufw allow 5432/tcp >/dev/null
ufw --force enable >/dev/null

# --- PostgreSQL -----------------------------------------------------------------------------------
devlab_pg_install
devlab_pg_sql "create role shop login"
devlab_pg_sql "create database shop owner shop"
CONF_DIR=$(dirname "$(devlab_pg_sql 'show config_file')")
HBA=$(devlab_pg_sql 'show hba_file')
echo "listen_addresses = '*'" >"$CONF_DIR/conf.d/50-network.conf"
cat >>"$HBA" <<'HBA'
host    postgres    shop    web1    trust    # devlab setup only
# The shop, and the reports from the office. Addresses change all the time there.
host    all    all    0.0.0.0/0    scram-sha-256
HBA
systemctl restart postgresql
devlab_pg_wait 60

# --- the nightly backup ---------------------------------------------------------------------------
command -v cron >/dev/null || devlab_apt_install cron
systemctl enable --now cron >/dev/null 2>&1
install -d -m 700 /var/backups/shop
install -m 777 files/shop-backup.sh /usr/local/bin/shop-backup
install -m 644 files/shop-backup.cron /etc/cron.d/shop-backup

# --- the exporter ---------------------------------------------------------------------------------
install -d -m 755 /usr/local/lib/db-exporter
install -m 644 files/exporter.py /usr/local/lib/db-exporter/exporter.py
install -m 644 files/db-exporter.service /etc/systemd/system/db-exporter.service
systemctl daemon-reload
systemctl enable db-exporter >/dev/null 2>&1
systemctl restart db-exporter
for _ in $(seq 20); do
  curl -fs -m 5 http://127.0.0.1:9187/metrics 2>/dev/null | grep -x 'pg_up 1' >/dev/null && break
  sleep 1
done
curl -fs -m 5 http://127.0.0.1:9187/metrics | grep -x 'pg_up 1' >/dev/null
echo "db: PostgreSQL is ready for the shop."
