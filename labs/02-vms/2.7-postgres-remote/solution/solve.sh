#!/usr/bin/env bash
# Lab 2.7 solution, db part: install PostgreSQL, role and database shop, listen on the network,
# let only web1 in (by its name, so a new address after a restart still works), with SCRAM.
set -euo pipefail
# shellcheck source=/dev/null
source /opt/devlab/lib/postgres.sh

devlab_apt_install postgresql
devlab_pg_wait 60

if [ -z "$(devlab_pg_sql "select 1 from pg_roles where rolname = 'shop'")" ]; then
  devlab_pg_sql "create role shop login password 'kettle-orbit-73'"
fi
if [ -z "$(devlab_pg_sql "select 1 from pg_database where datname = 'shop'")" ]; then
  devlab_pg_sql "create database shop owner shop"
fi

CONF_DIR=$(dirname "$(devlab_pg_sql 'show config_file')")
HBA=$(devlab_pg_sql 'show hba_file')
echo "listen_addresses = '*'" >"$CONF_DIR/conf.d/listen.conf"
grep -q '^host  *shop  *shop  *web1 ' "$HBA" ||
  echo 'host    shop    shop    web1    scram-sha-256' >>"$HBA"
systemctl restart postgresql
devlab_pg_wait 60
devlab_pg_sql "select line_number, type, database, user_name, address, auth_method from pg_hba_file_rules"
