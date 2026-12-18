#!/usr/bin/env bash
# Lab 8.1 check on lb, a stranger on the same network as db. It tries PostgreSQL on db's address,
# and then on db's tunnel address, sent straight to db: a machine on the same network can do that
# with one route, and Linux answers on any of its addresses, whichever card a packet came in on. It
# also sends a few WireGuard-port packets to db, which check-db-net.sh counts on db. The route is
# removed again (trap). It does nothing when db's address in /etc/hosts isn't db's any more
# (devlab_peer_ip). Check can be clicked again.
# shellcheck source=/dev/null
source /opt/devlab/lib/check.sh
# shellcheck source=/dev/null
source /opt/devlab/lib/peer.sh

DB_TUN=10.99.0.1
WG_PORT=51820
cleanup() { ip route delete "$DB_TUN/32" >/dev/null 2>&1 || true; }
trap cleanup EXIT
cleanup
# Everything below goes to this one address, and only when it is db's today (on success
# devlab_peer_ip prints only the address, on failure only the reason).
if ! DB_IP=$(devlab_peer_ip db 2>&1); then
  check "devlab knows where db is (its address in /etc/hosts is a machine next to lb that answers on port 22)" 'false'
  info "$DB_IP: $DEVLAB_PEER_HINT"
  finish
fi
# reaches <address> <port>: a TCP connection opens within 3 s.
# shellcheck disable=SC2016 # $1/$2 expand in the inner bash, on purpose
reaches() { timeout 3 bash -c 'exec 3<>"/dev/tcp/$1/$2"' _ "$1" "$2" 2>/dev/null; }

DIRECT=0
reaches "$DB_IP" 5432 && DIRECT=1
check "from lb, PostgreSQL on db's address ($DB_IP:5432) doesn't answer" "[ $DIRECT = 0 ]"

ROUTED=0
ip route add "$DB_TUN/32" via "$DB_IP" >/dev/null 2>&1 && ROUTED=1
THROUGH=0
[ "$ROUTED" = 1 ] && reaches "$DB_TUN" 5432 && THROUGH=1
check "from lb, PostgreSQL doesn't answer either when lb sends to the tunnel address $DB_TUN straight to db (db's firewall lets 5432 in only through the tunnel)" \
  "[ $ROUTED = 1 ] && [ $THROUGH = 0 ]"
[ "$ROUTED" = 1 ] || info "devlab could not add its test route to $DB_TUN via db"
cleanup

# For check-db-net.sh: five packets to db's WireGuard port. WireGuard never answers a packet it
# can't read, so whether they got in can only be seen on db.
for _ in 1 2 3 4 5; do
  echo "devlab 8.1 check" >"/dev/udp/$DB_IP/$WG_PORT" 2>/dev/null
  sleep 0.2
done
finish
