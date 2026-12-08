#!/usr/bin/env bash
# Lab 2.12 (db), part 1 of the working stack: PostgreSQL with the role and database shop, listening
# on the network, letting only web1 in (SCRAM), as at the end of lab 2.7. break-db.sh breaks it
# later, after the shop has filled its tables. Safe to run more than once: a PostgreSQL left from an
# earlier attempt is removed with its data.
set -euo pipefail
# shellcheck source=/dev/null
source /opt/devlab/lib/postgres.sh

LAB=2.12-site-down-3am
STATE=/var/lib/devlab/$LAB

devlab_pg_purge
rm -rf "$STATE"
install -d -m 700 "$STATE"
devlab_pg_install
devlab_pg_sql "create role shop login password 'kettle-orbit-73'"
devlab_pg_sql "create database shop owner shop"

CONF_DIR=$(dirname "$(devlab_pg_sql 'show config_file')")
HBA=$(devlab_pg_sql 'show hba_file')
echo "listen_addresses = '*'" >"$CONF_DIR/conf.d/50-network.conf"
echo 'host    shop    shop    web1    scram-sha-256' >>"$HBA"
systemctl restart postgresql
devlab_pg_wait 60
echo "db: PostgreSQL listens on the network and lets web1 in as shop."
