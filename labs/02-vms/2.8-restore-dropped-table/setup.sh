#!/usr/bin/env bash
# Lab 2.8 (db): PostgreSQL with the shop's database (role and database `shop`, the shop's tables),
# a month of orders, and three nightly dumps (custom format) in /var/backups/postgres:
#   3 nights ago  good, older
#   2 nights ago  good: the newest usable one
#   last night    truncated (the backup job was killed while writing it)
# Between the good dump and the broken one, two products were added. This morning `orders` was
# dropped. The data is generated the same way every time (no random numbers); only the dates follow
# the day setup runs. Answers (dump names, order counts and checksums, OIDs) go to
# /var/lib/devlab/<lab>/ (mode 700).
# Safe to run more than once: PostgreSQL is removed and installed again first, so databases or
# roles the learner made are gone too.
set -euo pipefail
# shellcheck source=/dev/null
source /opt/devlab/lib/postgres.sh

LAB=2.8-restore-dropped-table
ANSWERS=/var/lib/devlab/$LAB
BACKUPS=/var/backups/postgres
BACKUP_LOG=/var/log/pg-backup.log

devlab_pg_purge
rm -rf "$ANSWERS" "$BACKUPS" "$BACKUP_LOG"
devlab_pg_install

sql() { devlab_pg_sql -d shop "$1"; }
# The orders table as "count md5": the check computes the same thing.
orders_sum() {
  sql "select count(*) || ' ' || coalesce(md5(string_agg(concat_ws('|', id, product_id, quantity,
         total_cents, extract(epoch from created_at)), E'\n' order by id)), '-') from orders"
}
# add_orders N FROM TO PRODUCTS SALT: N orders spread evenly between two times (UTC), for the
# products with id 1..PRODUCTS, as the shop would have written them.
add_orders() {
  sql "set role shop;
    insert into orders (product_id, quantity, total_cents, created_at)
    select p.id, g.q, p.price_cents * g.q, g.ts
    from (select i, 1 + (i * 7 + $5) % $4 as pid, 1 + (i * 13 + $5) % 3 as q,
                 date_trunc('second', timestamptz '$2' + (timestamptz '$3' - timestamptz '$2') * i / ($1 + 1)) as ts
          from generate_series(1, $1) as i) g
    join products p on p.id = g.pid
    order by g.i"
}
# night N: the date N days ago (UTC), as YYYY-MM-DD.
night() { date -u -d "$(date -u +%F) - $1 days" +%F; }
# dump DAYS_AGO: the nightly backup job of that night (as the postgres user, custom format).
dump() {
  local day file
  day=$(night "$1")
  file=$BACKUPS/shop-$day.dump
  runuser -u postgres -- pg_dump -Fc -d shop -f "$file"
  chmod 640 "$file"
  touch -d "${day}T01:00:04Z" "$file"
  echo "$file"
}
backup_log() { echo "$1T$2Z pg-backup: $3" >>"$BACKUP_LOG"; }

echo "Creating the shop's database..."
devlab_pg_sql "create role shop login password '$(openssl rand -hex 16)'"
devlab_pg_sql "create database shop owner shop"
sql "set role shop; $(cat files/schema.sql)"
install -d -o postgres -g postgres -m 755 "$BACKUPS"
install -d -m 700 "$ANSWERS"

echo "Writing a month of orders and three nightly dumps..."
D33=$(night 33)
D4=$(night 4)
D3=$(night 3)
D2=$(night 2)
D1=$(night 1)
TODAY=$(night 0)
add_orders 4000 "${D33}T08:00:00Z" "${D4}T22:00:00Z" 5 0
OLD_ORDERS=$(orders_sum)
OLD_DUMP=$(dump 3)

# The next day: some cancelled orders were deleted, new orders came in.
sql "delete from orders where id % 97 = 0"
add_orders 600 "${D3}T08:00:00Z" "${D3}T22:00:00Z" 5 3
GOOD_ORDERS=$(orders_sum)
GOOD_DUMP=$(dump 2)

# The day after the good dump: two new products, and orders for them too.
sql "set role shop; insert into products (name, price_cents, stock) values
       ('Desk lamp', 3400, 25), ('Water bottle', 1500, 60)"
add_orders 500 "${D2}T08:00:00Z" "${D2}T22:00:00Z" 7 5
BROKEN_DUMP=$(dump 1)
# The job was killed while writing (the dump's list of contents is complete, the data is cut off).
truncate -s $(($(stat -c %s "$BROKEN_DUMP") * 55 / 100)) "$BROKEN_DUMP"
touch -d "${D1}T01:00:03Z" "$BROKEN_DUMP"
runuser -u postgres -- pg_restore -l "$BROKEN_DUMP" >/dev/null
if runuser -u postgres -- pg_restore -f /dev/null "$BROKEN_DUMP" 2>/dev/null; then
  echo "The broken dump still restores; truncate it further." >&2
  exit 1
fi

# Yesterday and this morning: more orders, then the accident.
add_orders 400 "${D1}T08:00:00Z" "${TODAY}T00:30:00Z" 7 2
sql "drop table orders"

# The backup job's log: one run per night (it first removes the oldest dump, keeping 3), and last
# night's run never ended.
for n in 6 5 4 3 2 1; do
  day=$(night "$n")
  backup_log "$day" "01:00:01" "removing $BACKUPS/shop-$(night $((n + 3))).dump (keeping 3)"
  backup_log "$day" "01:00:01" "dumping database shop to $BACKUPS/shop-$day.dump"
  if [ "$n" != 1 ]; then
    # Rotated-away dumps (older, a little smaller) only appear in the log.
    size=$(stat -c %s "$BACKUPS/shop-$day.dump" 2>/dev/null ||
      echo $(($(stat -c %s "$OLD_DUMP") - (n - 3) * 1187)))
    backup_log "$day" "01:00:04" "done ($size bytes)"
  fi
done
chmod 644 "$BACKUP_LOG"

NEW_PRODUCTS=$(sql "select string_agg(id || ':' || name, ',' order by id) from products where id > 5")
cat >"$ANSWERS/answers.env" <<EOF
OLD_DUMP=$OLD_DUMP
OLD_ORDERS="$OLD_ORDERS"
GOOD_DUMP=$GOOD_DUMP
GOOD_ORDERS="$GOOD_ORDERS"
BROKEN_DUMP=$BROKEN_DUMP
NEW_PRODUCTS="$NEW_PRODUCTS"
PRODUCTS_OID=$(sql "select 'public.products'::regclass::oid")
DB_OID=$(devlab_pg_sql "select oid from pg_database where datname = 'shop'")
EOF
chmod 600 "$ANSWERS/answers.env"

echo "Lab ready: the shop's database has no orders table; dumps are in $BACKUPS."
