#!/usr/bin/env bash
# Lab 2.8 check (db). Commands are single-quoted on purpose (they run later, in check()).
# The check reads the database. The one write, a test order, runs in a transaction that is rolled
# back, and the id it took from the sequence is given back (trap), so Check can be clicked again.
# shellcheck disable=SC2016
# shellcheck source=/dev/null
source /opt/devlab/lib/check.sh
# shellcheck source=/dev/null
source /opt/devlab/lib/postgres.sh

LAB=2.8-restore-dropped-table
ANSWERS=/var/lib/devlab/$LAB
if [ ! -f "$ANSWERS/answers.env" ]; then
  check "the lab is set up (devlab's notes from setup are missing: click Reset)" 'false'
  finish
fi
# shellcheck source=/dev/null
source "$ANSWERS/answers.env"

sql() { devlab_pg_sql -d shop "$1" 2>/dev/null; }

if ! devlab_pg_sql 'select 1' >/dev/null 2>&1; then
  check "PostgreSQL is running (systemctl status postgresql)" 'false'
  finish
fi

# --- orders is back, with the rows of the newest good dump --------------------------------------
HAS_ORDERS=$(sql "select to_regclass('public.orders') is not null")
export HAS_ORDERS
check "the table orders exists again in the database shop" 'test "$HAS_ORDERS" = t'
NOT_SEEN=""
[ "$HAS_ORDERS" = t ] || NOT_SEEN=" (not checked: there is no orders table)"

# Same "count md5" as setup computed for each dump.
ORDERS=""
if [ "$HAS_ORDERS" = t ]; then
  ORDERS=$(sql "select count(*) || ' ' || coalesce(md5(string_agg(concat_ws('|', id, product_id,
      quantity, total_cents, extract(epoch from created_at)), E'\n' order by id)), '-') from orders")
fi
export ORDERS GOOD_ORDERS
GOOD_COUNT=${GOOD_ORDERS%% *}
check "orders has exactly the rows of the newest good dump, $(basename "$GOOD_DUMP") ($GOOD_COUNT orders)$NOT_SEEN" \
  'test -n "$ORDERS" && test "$ORDERS" = "$GOOD_ORDERS"'
if [ -n "$ORDERS" ] && [ "$ORDERS" != "$GOOD_ORDERS" ]; then
  count=${ORDERS%% *}
  if [ "$ORDERS" = "$OLD_ORDERS" ]; then
    info "orders holds the rows of $(basename "$OLD_DUMP"); there is a newer dump that works"
  elif [ "$count" = 0 ]; then
    info "orders is empty. Did its data come from $(basename "$BROKEN_DUMP")? Try restoring each dump into nothing first: pg_restore -f /dev/null FILE"
  else
    info "orders has $count rows, the good dump has $GOOD_COUNT (or the rows differ); orders placed after that dump can't come back, and nothing else should be added"
  fi
fi

# --- the constraints ----------------------------------------------------------------------------
# A primary key on (id) and a validated foreign key (product_id) -> products.
constraint_on() {
  sql "select count(*) from pg_constraint c
         join pg_attribute a on a.attrelid = c.conrelid and a.attname = '$2'
       where c.conrelid = 'public.orders'::regclass and c.contype = '$1'
         and c.conkey = array[a.attnum] and c.convalidated
         and ('$1' = 'p' or c.confrelid = 'public.products'::regclass)"
}
PK=0
FK=0
if [ "$HAS_ORDERS" = t ]; then
  PK=$(constraint_on p id)
  FK=$(constraint_on f product_id)
fi
export PK FK
check "orders has its primary key on id again$NOT_SEEN" 'test "${PK:-0}" -ge 1'
check "orders has its foreign key again: product_id must be the id of a product$NOT_SEEN" \
  'test "${FK:-0}" -ge 1'

# --- a new order can be stored ------------------------------------------------------------------
# As the shop does it: as the role shop, without an id (the identity column picks the next one).
# In a transaction that is rolled back; the id the sequence handed out is given back afterwards.
SEQ=""
SEQ_WAS=""
restore_sequence() {
  if [ -n "$SEQ" ] && [ -n "$SEQ_WAS" ]; then
    devlab_pg_sql -d shop "select setval('$SEQ', ${SEQ_WAS%|*}, ${SEQ_WAS#*|})" >/dev/null 2>&1 || true
    SEQ_WAS=""
  fi
}
trap restore_sequence EXIT
INSERT_ERR=""
if [ "$HAS_ORDERS" = t ]; then
  SEQ=$(sql "select pg_get_serial_sequence('public.orders', 'id')")
  if [ -n "$SEQ" ]; then
    SEQ_WAS=$(sql "select last_value || '|' || is_called from $SEQ")
  fi
  INSERT_ERR=$(devlab_pg_sql -d shop "begin;
    set local role shop;
    insert into orders (product_id, quantity, total_cents, created_at)
      select min(id), 1, min(price_cents), now() from products;
    rollback;" 2>&1 >/dev/null) || INSERT_ERR=${INSERT_ERR:-failed}
  restore_sequence
fi
export INSERT_ERR
check "the shop can store a new order (as the role shop, with the next id from orders' identity)$NOT_SEEN" \
  'test "$HAS_ORDERS" = t && test -z "$INSERT_ERR"'
if [ "$HAS_ORDERS" = t ] && [ -n "$INSERT_ERR" ]; then
  max_id=$(sql "select coalesce(max(id), 0) from orders")
  case "$INSERT_ERR" in
    *'null value in column "id"'*)
      info "orders.id gets no value by itself: the column lost its identity (in the dump's list, it is a separate SEQUENCE entry)" ;;
    *duplicate\ key*)
      info "the next id orders' identity hands out is already taken (orders has ids up to $max_id): its sequence starts too low (in the dump's list, its value is a separate SEQUENCE SET entry)" ;;
    *'permission denied'*)
      info "the role shop may not write to orders (owner: $(sql "select tableowner from pg_tables where schemaname = 'public' and tablename = 'orders'")); the shop's tables belong to shop" ;;
    *)
      info "PostgreSQL said: $(echo "$INSERT_ERR" | grep -m 1 -E 'ERROR|FATAL' || echo "$INSERT_ERR" | head -n 1)" ;;
  esac
fi

# --- today's products and the products table itself ---------------------------------------------
NOW_PRODUCTS=$(sql "select string_agg(id || ':' || name, ',' order by id) from products where id > 5")
export NOW_PRODUCTS NEW_PRODUCTS
NEW_NAMES=$(echo "$NEW_PRODUCTS" | tr ',' '\n' | cut -d: -f2- | paste -sd ',' | sed 's/,/ and /')
check "the two products added after the good dump ($NEW_NAMES) are still there" \
  'test -n "$NOW_PRODUCTS" && test "$NOW_PRODUCTS" = "$NEW_PRODUCTS"'
NOW_PRODUCTS_OID=$(sql "select to_regclass('public.products')::oid")
NOW_DB_OID=$(devlab_pg_sql "select oid from pg_database where datname = 'shop'" 2>/dev/null)
export NOW_PRODUCTS_OID NOW_DB_OID PRODUCTS_OID DB_OID
check "products is still the same table (not dropped and created again by a restore)" \
  'test "$NOW_DB_OID" = "$DB_OID" && test "$NOW_PRODUCTS_OID" = "$PRODUCTS_OID"'
if [ -n "$NOW_DB_OID" ] && [ "$NOW_DB_OID" != "$DB_OID" ]; then
  info "the database shop itself is new (dropped and created again): only orders was lost, so restore only orders"
elif [ -n "$NOW_PRODUCTS_OID" ] && [ "$NOW_PRODUCTS_OID" != "$PRODUCTS_OID" ]; then
  info "products was dropped and created again (a restore with --clean, or of the whole dump?): only orders was lost"
fi

trap - EXIT
restore_sequence
finish
