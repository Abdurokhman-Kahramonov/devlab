#!/usr/bin/env bash
# Lab 6.4: what the accident (files/friday.sh) and the check know about the shop's database. setup.sh puts this file into the
# lab's folder for root, and both read it there. It needs cloud.sh.
# shellcheck disable=SC2034 # the two scripts use these

# The three names that the README fixes.
DB=acme-shop
SNAPSHOT=before-friday

# db_password: the password in the learner's ~/shop/db.env. The file is read as `learner`, as data: nothing in it is run. Only
# one word of visible characters counts; nothing when there is none.
db_password() {
  local value
  value=$(devlab_cloud_learner head -c 4000 /home/learner/shop/db.env | tr -d '\r\0' | sed -n 's/^DB_PASSWORD=//p' | sed -n 1p)
  [[ ${#value} -ge 8 && ${#value} -le 128 && ! $value =~ [^[:graph:]] ]] && printf '%s\n' "$value"
}

# db_where <name>: stdin is the answer of describe-db-instances; prints "<status> <address> <port>", or nothing when there is no
# database with this name.
db_where() {
  jq -r --arg name "$1" '.DBInstances[]? | select(.DBInstanceIdentifier == $name)
    | "\(.DBInstanceStatus // "unknown") \(.Endpoint.Address // "-") \(.Endpoint.Port // 0)"'
}

# db_sql <address> <port> <password> <query>: as the user shop in the database shop. The password goes through the environment.
# Queries are the scripts' own words; what comes from outside gets into them only as a number or as a time that was looked at.
# The check's lock (9) stays here. The path is set, because the learner can have changed it for his user.
db_sql() {
  [[ $1 =~ ^[A-Za-z0-9.-]+$ && $2 =~ ^[0-9]{2,5}$ ]] || return 2
  (
    exec 9>&-
    export PGPASSWORD=$3 PGCONNECT_TIMEOUT=5
    exec timeout -k 5 30 psql -X -q -w -At -F '|' -v ON_ERROR_STOP=1 -h "$1" -p "$2" -U shop -d shop \
      -c "set search_path = pg_catalog, public; set lock_timeout = '5s'; set statement_timeout = '20s'" -c "$4" </dev/null
  )
}

# "<products there?>|<orders?>|<vouchers?>|<columns of vouchers' primary key>|<comment of vouchers>", t or f for the first three.
DB_FACTS="select to_regclass('public.products') is not null, to_regclass('public.orders') is not null,
  to_regclass('public.vouchers') is not null,
  coalesce((select string_agg(a.attname, ',' order by k.place)
    from pg_constraint c cross join lateral unnest(c.conkey) with ordinality as k(number, place)
    join pg_attribute a on a.attrelid = c.conrelid and a.attnum = k.number
    where c.conrelid = to_regclass('public.vouchers') and c.contype = 'p'), ''),
  coalesce(left(obj_description(to_regclass('public.vouchers'), 'pg_class'), 100), '')"

# The vouchers, one per line, in the form of setup's own list. The types of the columns don't matter, their content does.
DB_VOUCHERS="select left(code::text, 100), percent::int, left(customer::text, 100), to_char(valid_until::date, 'YYYY-MM-DD')
  from public.vouchers limit 1000"

# One order per line. With "where" behind it.
DB_ORDERS="select id, product_id, quantity, total_cents, to_char(created_at at time zone 'UTC', 'YYYY-MM-DD\"T\"HH24:MI:SS.US\"Z\"')
  from public.orders"

# same_vouchers <file>: is this the list that setup has made? The order of the lines doesn't matter.
same_vouchers() { LC_ALL=C sort "$1" | cmp -s - "$STATE/vouchers"; }
