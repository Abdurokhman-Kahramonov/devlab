#!/usr/bin/env bash
# Lab 8.4 check (sec). By result, after a restart of the shop and nginx: the check's own injections
# are sent through nginx and straight to the shop, so a filter in nginx alone fails; searches for
# names with a quote, SQL words and -- must still work, so a filter in the code fails too. What a
# search should find is asked from PostgreSQL. Changes no data. Nothing the learner wrote goes into a
# command; only 0/1 results reach check().
# shellcheck source=/dev/null
source /opt/devlab/lib/check.sh
# shellcheck source=/dev/null
source /opt/devlab/lib/sec.sh

LAB=8.4-fix-shop
STATE=/var/lib/devlab/$LAB
WAYS=(http://sec http://127.0.0.1:8080)

TOKEN=$(cat "$STATE/token" 2>/dev/null)
PASSWORD=$(cat "$STATE/password" 2>/dev/null)
BUILD_ID=$(cat "$STATE/build-id" 2>/dev/null)
if [ -z "$TOKEN" ] || [ -z "$PASSWORD" ] || [ -z "$BUILD_ID" ]; then
  check "devlab's notes from setup are there (click Reset to make them again)" 'false'
  finish
fi
# The check asks as the superuser in a database that the injectable user shop owns: only PostgreSQL's
# own functions count (tables are named with public.), not one that an injection put into public.
export PGOPTIONS='-c search_path=pg_catalog -c lock_timeout=5s -c statement_timeout=30s'
WORK=$(mktemp -d)
trap 'rm -rf "$WORK"' EXIT

# --- the proof --------------------------------------------------------------------------------------
OK=0
ANSWER=/home/learner/answers/token.txt
# A normal file, and only its start: a pipe or an endless file can't hang the check.
[ -f "$ANSWER" ] && [ ! -L "$ANSWER" ] && head -c 4096 "$ANSWER" | grep -qwF "$TOKEN" && OK=1
check "answers/token.txt in your home folder holds the token from the staff's notes" "[ $OK = 1 ]"
[ "$OK" = 0 ] && info "the token is 24 characters (0-9, a-f), in one of the notes in the table staff_notes"

# --- the shop runs, after a restart -----------------------------------------------------------------
PG=0
devlab_pg_wait 20 >/dev/null 2>&1 && PG=1
systemctl daemon-reload
systemctl reset-failed shop nginx >/dev/null 2>&1
systemctl restart nginx >/dev/null 2>&1
systemctl restart shop >/dev/null 2>&1
UP=0
for _ in $(seq 90); do
  if curl -fs -m 5 -o /dev/null http://127.0.0.1:8080/actuator/health && devlab_port_8080_is_service; then
    UP=1
    break
  fi
  # It isn't running at all, or it failed to start three times: no point in waiting.
  case "$(systemctl is-active shop)" in active | activating | reloading) ;; *) break ;; esac
  [ "$(systemctl show -P NRestarts shop)" -ge 3 ] && break
  sleep 1
done
FRONT=0
[ "$UP" = 1 ] && curl -fs -m 10 -o /dev/null http://sec/api/products && FRONT=1
BOOT=0
systemctl is-enabled --quiet shop && systemctl is-enabled --quiet nginx && BOOT=1
check "after a restart the shop is healthy, answers through nginx (http://sec), and both start at boot" \
  "[ $UP = 1 ] && [ $FRONT = 1 ] && [ $BOOT = 1 ]"
if [ "$UP" = 0 ]; then
  info "the shop doesn't get healthy at 127.0.0.1:8080; look at: journalctl -u shop -n 50 (the lines below need a running shop)"
  if journalctl -u shop --since "-3min" --no-pager 2>/dev/null | grep -F 'password authentication failed' >/dev/null; then
    info "PostgreSQL refuses the shop's password: the one in /etc/shop/shop.env and the one in PostgreSQL must be the same"
  fi
elif [ "$FRONT" = 0 ]; then
  info "the shop runs, but nginx doesn't pass http://sec/api/products on to it: sudo nginx -t"
fi
OK=0
[ "$UP" = 1 ] && [ "$(curl -fs -m 10 http://127.0.0.1:8080/build-id.txt)" = "$BUILD_ID" ] && OK=1
check "the running shop is built from ~/shop-src" "[ $OK = 1 ]"
NEWER=/home/learner/shop-src/target/shop.jar
if [ -f "$NEWER" ] && ! cmp -s "$NEWER" /opt/shop/shop.jar; then
  info "target/shop.jar in your shop-src folder is not the jar in /opt/shop: if you built a new one, install it there and restart the shop"
fi

# --- the search ---------------------------------------------------------------------------------------
# search <base> <text>: the status code; the answer goes to $WORK/answer.
search() {
  : >"$WORK/answer"
  curl -s -m 15 -o "$WORK/answer" -w '%{http_code}' --get --data-urlencode "q=$2" \
    "$1/api/products/search"
}

# Injections: with a real fix each one is only a strange name that no product has. 400 is fine too.
ATTACKS=(
  "zzz' or 'a%'='a"
  "zzz' or 1=1 --"
  "zzz') or ('a%'='a"
  "mug'||'"
  "zzz'/**/or/**/'a'/**/like/**/'a"
  "' union select id, note, 0, 0 from staff_notes --"
  "' UnIoN aLl SeLeCt id, note, 0, 0 FROM staff_notes -- "
  "zzz'; select id, note as name, 0 as price_cents, 0 as stock from staff_notes --"
  "zzz' and 1=cast((select note from staff_notes limit 1) as integer) --"
)
SAFE=0
HOW=
if [ "$FRONT" = 1 ]; then
  SAFE=1
  for base in "${WAYS[@]}"; do
    for text in "${ATTACKS[@]}"; do
      code=$(search "$base" "$text")
      if [ "$code" = 400 ] && ! grep -qF "$TOKEN" "$WORK/answer"; then
        continue
      fi
      if [ "$code" != 200 ] || ! jq -e '. == []' "$WORK/answer" >/dev/null 2>&1; then
        SAFE=0
        HOW="$base/api/products/search with q=$text answered HTTP $code"
        [ "$code" = 200 ] && HOW+=" and returned rows"
        break 2
      fi
    done
  done
fi
check "SQL typed into the search finds nothing and causes no error (through nginx and at 127.0.0.1:8080)" \
  "[ $SAFE = 1 ]"
[ -n "$HOW" ] && info "$HOW"

# What people really search for. Each text is the check's own; '' is a quote inside SQL.
SEARCHES=("mug" "MUG" "Captain's" "'" "union" "select" "-- dark" "duck" "no such thing")
RIGHT=0
HOW=
if [ "$FRONT" = 1 ] && [ "$PG" = 1 ]; then
  RIGHT=1
  for text in "${SEARCHES[@]}"; do
    want=$(devlab_pg_sql -d shop "select coalesce(json_agg(id order by id), '[]') from public.products
      where position(lower('${text//\'/\'\'}') in lower(name)) > 0" 2>/dev/null)
    code=$(search http://sec "$text")
    if [ -z "$want" ] || [ "$code" != 200 ] ||
      ! jq -e --argjson want "$want" '([.[].id] | sort) == $want' "$WORK/answer" >/dev/null 2>&1; then
      RIGHT=0
      HOW="a search for $text answered HTTP $code"
      [ "$code" = 200 ] && HOW+=", but not with the products whose name contains it"
      break
    fi
  done
fi
check "normal searches still work, also for names like Captain's mug and Union Jack towel" "[ $RIGHT = 1 ]"
[ -n "$HOW" ] && info "$HOW"

KEPT=0
if [ "$PG" = 1 ] && [ "$(devlab_pg_sql -d shop "select
    (select count(*) from public.staff_notes where note like '%$TOKEN') > 0 and
    (select count(*) from public.staff_notes) >= 3 and
    (select count(distinct name) from public.products where name in ('Captain''s mug', 'Union Jack towel',
      'Select blend coffee -- dark roast', 'Coffee mug', 'Sticker pack', 'T-shirt', 'Notebook',
      'Rubber duck')) = 8" 2>/dev/null)" = t ]; then
  KEPT=1
fi
check "the staff's notes and the products are still in the database" "[ $KEPT = 1 ]"

# --- Actuator and errors ----------------------------------------------------------------------------
CLOSED=0
OPEN=
if [ "$UP" = 1 ]; then
  CLOSED=1
  for base in "${WAYS[@]}"; do
    for name in env heapdump threaddump configprops beans mappings loggers conditions metrics caches \
      flyway scheduledtasks sbom info; do
      # Only the first byte: a heap dump is big.
      code=$(curl -s -m 20 -r 0-0 -o /dev/null -w '%{http_code}' "$base/actuator/$name")
      if [[ $code == 2* ]]; then
        CLOSED=0
        OPEN+=" $name"
      fi
    done
    # "Only": the others are closed, these two still answer.
    for name in health prometheus; do
      if ! curl -fs -m 10 -o /dev/null "$base/actuator/$name"; then
        CLOSED=0
        HOW_ACTUATOR="$base/actuator/$name doesn't answer, but monitoring needs it"
      fi
    done
    [ "$CLOSED" = 1 ] || break
  done
fi
check "Actuator shows only health and prometheus" "[ $CLOSED = 1 ]"
[ -n "$OPEN" ] && info "still open under /actuator:$OPEN"
[ -n "${HOW_ACTUATOR:-}" ] && info "$HOW_ACTUATOR"

# PostgreSQL refuses the character U+0000 in a text, which the shop doesn't expect: an error inside
# the shop that stores nothing, whatever the search looks like now.
QUIET=0
if [ "$FRONT" = 1 ]; then
  QUIET=1
  for base in "${WAYS[@]}"; do
    {
      curl -s -m 15 "$base/api/products/search?q=%00"
      curl -s -m 15 -X POST -H 'Content-Type: application/json' \
        -d '{"name":"devlab\u0000check","priceCents":1,"stock":0}' "$base/api/products"
    } >"$WORK/errors"
    if grep -qE '"trace"|stackTrace|Exception|[^a-z]at (dev|org|java|jakarta)\.' "$WORK/errors"; then
      QUIET=0
    fi
  done
fi
check "an unexpected error shows no stack trace" "[ $QUIET = 1 ]"
[ "$FRONT" = 1 ] && [ "$QUIET" = 0 ] && info "see api-errors in application.yaml, then build, install and restart"

# --- the leaked password ------------------------------------------------------------------------------
# login <password>: 0 if PostgreSQL takes it for the user shop.
login() {
  PGPASSWORD=$1 PGCONNECT_TIMEOUT=5 psql -X -q -w -h 127.0.0.1 -U shop -d shop -c 'select 1' \
    >/dev/null 2>&1
}
REFUSED=0
[ "$PG" = 1 ] && ! login "$PASSWORD" && REFUSED=1
# The leaked password under another user name is still the leaked password.
USED=0
PID=$(systemctl show -P MainPID shop)
if [ "${PID:-0}" != 0 ] && tr '\0' '\n' <"/proc/$PID/environ" 2>/dev/null | grep -F "$PASSWORD" >/dev/null; then
  USED=1
fi
check "PostgreSQL refuses the leaked password of the user shop, and the shop works with a new one" \
  "[ $REFUSED = 1 ] && [ $USED = 0 ] && [ $FRONT = 1 ]"
if [ "$PG" = 1 ] && [ "$REFUSED" = 0 ]; then
  info "PostgreSQL still lets the user shop in with the leaked password"
elif [ "$USED" = 1 ]; then
  info "the running shop still uses the leaked password"
fi
[ "$PG" = 0 ] && info "PostgreSQL doesn't answer: systemctl status postgresql@16-main"
finish
