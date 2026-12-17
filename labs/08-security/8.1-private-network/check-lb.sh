#!/usr/bin/env bash
# Lab 8.1 check on lb, a stranger on the same network as db. It tries PostgreSQL on db's address,
# and then on db's tunnel address, sent straight to db: a machine on the same network can do that
# with one route, and Linux answers on any of its addresses, whichever card a packet came in on. It
# also sends a few WireGuard-port packets to db, which check-db-net.sh counts on db. The route is
# removed again (trap). Check can be clicked again.
# Commands for check() and bash -c are single-quoted on purpose: they expand later (SC2016).
# shellcheck disable=SC2016
# shellcheck source=/dev/null
source /opt/devlab/lib/check.sh

DB_TUN=10.99.0.1
WG_PORT=51820
DB_IP=$(getent ahostsv4 db | awk 'NR == 1 {print $1}')
cleanup() { ip route delete "$DB_TUN/32" >/dev/null 2>&1 || true; }
trap cleanup EXIT
cleanup
# reaches <address> <port>: a TCP connection opens within 3 s.
reaches() { timeout 3 bash -c 'exec 3<>"/dev/tcp/$1/$2"' _ "$1" "$2" 2>/dev/null; }
export -f reaches

check "from lb, PostgreSQL on db's address ($DB_IP:5432) doesn't answer" \
  "[ -n '$DB_IP' ] && ! reaches '$DB_IP' 5432"

ROUTED=0
[ -n "$DB_IP" ] && ip route add "$DB_TUN/32" via "$DB_IP" >/dev/null 2>&1 && ROUTED=1
check "from lb, PostgreSQL doesn't answer either when lb sends to the tunnel address $DB_TUN straight to db (db's firewall lets 5432 in only through the tunnel)" \
  "[ $ROUTED = 1 ] && ! reaches $DB_TUN 5432"
[ "$ROUTED" = 1 ] || info "devlab could not add its test route to $DB_TUN via db"
cleanup

# For check-db-net.sh: five packets to db's WireGuard port. WireGuard never answers a packet it
# can't read, so whether they got in can only be seen on db.
if [ -n "$DB_IP" ]; then
  for _ in 1 2 3 4 5; do
    echo "devlab 8.1 check" >"/dev/udp/$DB_IP/$WG_PORT" 2>/dev/null
    sleep 0.2
  done
fi
finish
