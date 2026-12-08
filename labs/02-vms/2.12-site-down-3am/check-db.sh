#!/usr/bin/env bash
# Lab 2.12 check on db. It only reads: PostgreSQL's catalogs, the products (count and checksum,
# compared with what setup noted before anything broke), and one login attempt with a wrong
# password from db's own address. Check can be clicked again.
# shellcheck source=/dev/null
source /opt/devlab/lib/check.sh
# shellcheck source=/dev/null
source /opt/devlab/lib/postgres.sh

LAB=2.12-site-down-3am
STATE=/var/lib/devlab/$LAB
DB_IP=$(ip -4 -o addr show scope global | awk '{print $4}' | cut -d/ -f1 | head -n 1)
sql() { devlab_pg_sql "$@" 2>/dev/null; }

RUNNING=0
sql 'select 1' >/dev/null && RUNNING=1
check "PostgreSQL on db is running" "[ $RUNNING = 1 ]"
if [ "$RUNNING" != 1 ]; then
  for line in "PostgreSQL listens on db's network address, port 5432" \
    "pg_hba.conf doesn't let everyone in" "the shop's products are all still there, unchanged"; do
    check "$line (not checked: PostgreSQL doesn't answer on db)" 'false'
  done
  finish
fi

# --- on the network ------------------------------------------------------------------------------
LISTENS=0
# shellcheck disable=SC2016 # $1 belongs to the inner bash
[ -n "$DB_IP" ] && timeout 3 bash -c 'exec 3<>"/dev/tcp/$1/5432"' _ "$DB_IP" 2>/dev/null && LISTENS=1
check "PostgreSQL listens on db's network address (${DB_IP:-unknown}), port 5432" "[ $LISTENS = 1 ]"
LISTEN_NOW=$(sql "show listen_addresses")
LISTEN_FILE=$(sql "select setting from pg_file_settings where name = 'listen_addresses' order by seqno desc limit 1")
if [ -n "$LISTEN_FILE" ] && [ "$LISTEN_FILE" != "$LISTEN_NOW" ]; then
  info "the configuration says listen_addresses = '$LISTEN_FILE', but PostgreSQL still uses '$LISTEN_NOW': this setting needs a restart, a reload is not enough"
fi

# --- pg_hba.conf: not open to everyone ----------------------------------------------------------
# Rules for network logins that trust anyone, or that let shop in from every address or a whole
# network (any mask but /32; loopback doesn't count). Same rules as lab 2.7.
hba_lines() {
  sql "select string_agg(file_name || ':' || line_number, ', ' order by rule_number)
       from pg_hba_file_rules where error is null and type like 'host%' and $1"
}
TRUST_LINES=$(hba_lines "auth_method = 'trust'")
OPEN_LINES=$(hba_lines "auth_method <> 'reject'
    and database && array['all', 'shop', 'sameuser', 'samerole']
    and user_name && array['all', 'shop']
    and (address in ('all', 'samenet')
         or (netmask is not null
             and netmask not in ('255.255.255.255', 'ffff:ffff:ffff:ffff:ffff:ffff:ffff:ffff')
             and address not like '127.%' and address <> '::1'))")
# What the running server does with a login from db's own address (not web1): no rule may match.
PROBE=$( (cd / && runuser -u nobody -- env -i PATH=/usr/bin:/bin \
  PGPASSWORD=devlab-not-the-password PGCONNECT_TIMEOUT=5 \
  psql -X -w -tAc 'select 1' "host=$DB_IP user=shop dbname=shop sslmode=disable" 2>&1))
LET_IN=0
if [ "$PROBE" = 1 ] || grep -q "password authentication failed" <<<"$PROBE"; then LET_IN=1; fi
check "pg_hba.conf doesn't let everyone in: no trust rule for network logins, no rule for every address or a whole network, and a login from db's own address is refused" \
  "[ -z '$TRUST_LINES' ] && [ -z '$OPEN_LINES' ] && [ $LET_IN = 0 ]"
[ -z "$TRUST_LINES" ] || info "trust (no password) on: $TRUST_LINES"
[ -z "$OPEN_LINES" ] || info "these rules let shop in from more addresses than web1's: $OPEN_LINES"
[ "$LET_IN" = 0 ] || info "a login as shop from db's own address $DB_IP was not refused by pg_hba.conf"

# --- the data -----------------------------------------------------------------------------------
SUM="select count(*) || '|' || md5(string_agg(id || ':' || name || ':' || price_cents || ':' || stock, ',' order by id)) from products"
WAS=$(cat "$STATE/products.sum" 2>/dev/null)
NOW=$(sql -d shop "$SUM")
check "the shop's products are all still there, unchanged (count and checksum as before the outage)" \
  "[ -n '$WAS' ] && [ '$NOW' = '$WAS' ]"
if [ -z "$WAS" ]; then
  info "devlab's note of the products from before the outage is missing: click Reset"
elif [ -z "$NOW" ]; then
  info "devlab can't read the table products in the database shop"
elif [ "${NOW%%|*}" != "${WAS%%|*}" ]; then
  info "products has ${NOW%%|*} rows; before the outage it had ${WAS%%|*}"
elif [ "$NOW" != "$WAS" ]; then
  info "products has as many rows as before the outage, but they changed"
fi
finish
