#!/usr/bin/env bash
# Lab 2.12 solution on db: listen on the network again (a restart, not a reload).
set -euo pipefail
# shellcheck source=/dev/null
source /opt/devlab/lib/postgres.sh
CONF_DIR=$(dirname "$(devlab_pg_sql 'show config_file')")
echo "listen_addresses = '*'" >"$CONF_DIR/conf.d/50-network.conf"
systemctl restart postgresql
devlab_pg_wait 60
