#!/usr/bin/env bash
# Lab 2.8 solution (db): find the newest dump that restores completely, then restore only what
# belongs to orders (table, identity, data, sequence value, primary and foreign key) into the live
# database, keeping everything else as it is.
set -euo pipefail
cd /

as_pg() { runuser -u postgres -- "$@"; }

DUMP=""
# Newest first (the file names carry the date).
while read -r f; do
  # A dump is usable when every part of it can be read: restore it into nothing.
  if as_pg pg_restore -f /dev/null "$f" 2>/dev/null; then
    DUMP=$f
    break
  fi
  echo "Skipping $f: it doesn't restore completely."
done < <(printf '%s\n' /var/backups/postgres/shop-*.dump | sort -r)
test -n "$DUMP"
echo "Newest usable dump: $DUMP"

LIST=$(mktemp)
trap 'rm -f "$LIST"' EXIT
as_pg pg_restore -l "$DUMP" |
  grep -E '(TABLE|TABLE DATA) public orders |SEQUENCE( SET)? public orders_id_seq |CONSTRAINT public orders ' \
    >"$LIST"
cat "$LIST"
chmod 644 "$LIST"
as_pg pg_restore -d shop -L "$LIST" --exit-on-error "$DUMP"
as_pg psql -X -d shop -c 'select count(*) as orders from orders'
