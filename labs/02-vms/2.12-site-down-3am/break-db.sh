#!/usr/bin/env bash
# Lab 2.12 (db), the fault: the setting that made PostgreSQL listen on the network is gone, so it
# listens on localhost only (its default) and web1 can't connect. Before that, setup notes the
# products (count and checksum) so the check can tell the data is still the same.
set -euo pipefail
# shellcheck source=/dev/null
source /opt/devlab/lib/postgres.sh

LAB=2.12-site-down-3am
STATE=/var/lib/devlab/$LAB

SUM="select count(*) || '|' || md5(string_agg(id || ':' || name || ':' || price_cents || ':' || stock, ',' order by id)) from products"
devlab_pg_sql -d shop "$SUM" >"$STATE/products.sum"
chmod 600 "$STATE/products.sum"
grep -q '^7|' "$STATE/products.sum"

CONF_DIR=$(dirname "$(devlab_pg_sql 'show config_file')")
rm -f "$CONF_DIR/conf.d/50-network.conf"
systemctl restart postgresql
devlab_pg_wait 60
[ "$(devlab_pg_sql 'show listen_addresses')" = localhost ]
echo "Lab ready on db (and something is wrong)."
