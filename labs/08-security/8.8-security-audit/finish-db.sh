#!/usr/bin/env bash
# Lab 8.8 (db), part 2, after the shop has filled its tables: web1's login without a password goes
# away (setup-db.sh), the products are noted for the check, and the nightly backup runs once, so its
# folder isn't empty. Safe to run more than once.
set -euo pipefail
# shellcheck source=/dev/null
source /opt/devlab/lib/postgres.sh
# shellcheck source=/dev/null
source files/audit-lib.sh

HBA=$(devlab_pg_sql 'show hba_file')
sed -i '/# devlab setup only$/d' "$HBA"
systemctl reload postgresql
if [ "$(devlab_pg_sql "select count(*) from pg_hba_file_rules where error is not null or (type like 'host%' and auth_method = 'trust')")" != 0 ]; then
  echo "pg_hba.conf still lets somebody in without a password, or has an error." >&2
  exit 1
fi

devlab_pg_sql -d shop "select id || '|' || name || '|' || price_cents from products order by id" >"$AUDIT_STATE/products"
chmod 600 "$AUDIT_STATE/products"
grep -q '|Gift card ' "$AUDIT_STATE/products"
/usr/local/bin/shop-backup
echo "db: $(wc -l <"$AUDIT_STATE/products") products, and a first backup."
