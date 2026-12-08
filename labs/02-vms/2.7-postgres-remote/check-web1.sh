#!/usr/bin/env bash
# Lab 2.7 check on web1. Commands are single-quoted on purpose (they run later, in check()).
# It only reads: logins with psql (one with a wrong password), the shop's health and API, and the
# shop's open connections. Check can be clicked again.
# shellcheck disable=SC2016
# shellcheck source=/dev/null
source /opt/devlab/lib/check.sh

# The password the shop uses (the README asks to keep the file as it is).
PASS=$(sed -n 's/^DB_PASSWORD=//p' /etc/shop/shop.env 2>/dev/null | tail -n 1)
PASS=${PASS:-kettle-orbit-73}
# db's address, the way the shop finds it (devlab's block in /etc/hosts).
DB_IP=$(getent ahostsv4 db | awk '{print $1; exit}')
export DB_IP
if [ -z "$DB_IP" ]; then
  info "web1 can't find the name db (getent hosts db); devlab writes it into /etc/hosts at Start"
fi

# psql_as PASSWORD [conninfo options]: one login to the database shop on db as shop, with nothing
# from the environment or a ~/.pgpass; prints psql's output and errors.
psql_as() {
  (cd / && runuser -u nobody -- env -i PATH=/usr/bin:/bin PGPASSWORD="$1" PGCONNECT_TIMEOUT=5 \
    psql -X -w -tA -c 'select 1' "host=db port=5432 user=shop dbname=shop ${2:-}" 2>&1)
}
LOGIN=$(psql_as "$PASS")
SCRAM=$(psql_as "$PASS" "require_auth=scram-sha-256")
WRONG=$(psql_as "not-$PASS")
export LOGIN SCRAM WRONG

check "psql on web1 logs in to the database shop on db as shop, with the password from /etc/shop/shop.env" \
  'test "$LOGIN" = 1'
if [ "$LOGIN" != 1 ]; then
  info "psql -h db -U shop shop says: $(grep -m 1 -E 'FATAL|error|refused|timeout' <<<"$LOGIN" || head -n 1 <<<"$LOGIN")"
fi
NOT_SEEN=""
[ "$LOGIN" = 1 ] || NOT_SEEN=" (not checked: the login above doesn't work yet)"
check "db checks the password with SCRAM-SHA-256$NOT_SEEN" 'test "$SCRAM" = 1'
if [ "$LOGIN" = 1 ] && [ "$SCRAM" != 1 ]; then
  info "the pg_hba.conf rule that matches web1 doesn't ask for a SCRAM password (trust? password? md5 with a password stored as MD5?)"
fi
WRONG_NOT_SEEN=""
if [ "$LOGIN" != 1 ] && ! grep -q "password authentication failed" <<<"$WRONG"; then
  WRONG_NOT_SEEN=$NOT_SEEN
fi
check "a wrong password is refused$WRONG_NOT_SEEN" 'grep -q "password authentication failed" <<<"$WRONG"'
if [ "$WRONG" = 1 ]; then
  info "a login with a wrong password got in: a trust rule lets web1 in without checking the password"
fi

# --- the shop -----------------------------------------------------------------------------------
# After a change the shop needs 20-40 s to start (longer the first time: it creates its tables).
# Wait up to 120 s, but only while systemd is still starting or restarting it, and only when the
# login above works (without it the shop can't get ready, so there is nothing to wait for).
ready() { curl -fs -m 5 http://localhost:8080/actuator/health/readiness | jq -e '.status == "UP"' >/dev/null; }
READY=0
WAIT=120
[ "$LOGIN" = 1 ] || WAIT=0
DEADLINE=$((SECONDS + WAIT))
while true; do
  if ready; then
    READY=1
    break
  fi
  [ "$SECONDS" -lt "$DEADLINE" ] || break
  case "$(systemctl is-active shop)" in
    active | activating | reloading) sleep 2 ;;
    *) break ;;
  esac
done
export READY
check "the shop is ready (/actuator/health/readiness is UP, which includes its database)" \
  'test "$READY" = 1'
if [ "$READY" != 1 ]; then
  state=$(systemctl is-active shop)
  if [ "$state" = failed ] || [ "$state" = inactive ]; then
    info "shop.service is $state: it failed several times and systemd stopped trying (systemctl status shop). When the database works, start it again: sudo systemctl restart shop (if systemd says the start request repeated too quickly: sudo systemctl reset-failed shop first)"
  else
    info "the shop is not ready; journalctl -u shop -n 50 shows why"
  fi
fi

# The shop's own connections: it keeps a pool of open connections to its database. With DB_URL
# missing it would run on its in-memory database and have none.
SHOP_PID=$(systemctl show -p MainPID --value shop)
DB_CONNS=0
if [ -n "$DB_IP" ] && [ "${SHOP_PID:-0}" != 0 ]; then
  DB_CONNS=$(ss -tnpH state established "( dport = :5432 )" |
    awk -v ip="$DB_IP" -v pid="pid=$SHOP_PID," '
      # The peer is "IP:5432", or "[::ffff:IP]:5432" when Java uses a dual-stack socket.
      BEGIN { gsub(/[.]/, "[.]", ip); re = "(^|:)" ip "]?:5432$" }
      $4 ~ re && index($0, pid) { n++ }
      END { print n + 0 }')
fi
export DB_CONNS
check "the shop's database connections go to PostgreSQL on db ($DB_IP:5432)" 'test "$DB_CONNS" -ge 1'
check "the shop lists its products (http://localhost:8080/api/products)" \
  'curl -fs -m 10 http://localhost:8080/api/products | jq -e "any(.[]; .name == \"Coffee mug\")"'
finish
