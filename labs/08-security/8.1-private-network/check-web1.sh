#!/usr/bin/env bash
# Lab 8.1 check on web1. It restarts the tunnel and then the shop, and records web1's normal
# network card (the one that leads to db) while the shop connects to its database and answers a few
# readiness requests (each one asks the database). Then it reads what happened: the handshake, the
# shop's connections, and what went over the wire. It also tries PostgreSQL on db's normal address.
# Nothing is changed for good; the capture file is removed. Check can be clicked again.
# Commands for check() and bash -c are single-quoted on purpose: they expand later (SC2016).
# shellcheck disable=SC2016
# shellcheck source=/dev/null
source /opt/devlab/lib/check.sh

DB_TUN=10.99.0.1
WEB1_TUN=10.99.0.2
WG_PORT=51820
DB_IP=$(getent ahostsv4 db | awk 'NR == 1 {print $1}')
DEV=$(ip -4 route get "${DB_IP:-127.0.0.1}" 2>/dev/null | grep -o 'dev [^ ]*' | head -n 1 | cut -d' ' -f2)
WORK=$(mktemp -d)
CAP_PID=
cleanup() {
  [ -z "$CAP_PID" ] || kill "$CAP_PID" 2>/dev/null
  rm -rf "$WORK"
}
trap cleanup EXIT
ready() {
  curl -fs -m 5 http://localhost:8080/actuator/health/readiness 2>/dev/null |
    jq -e '.status == "UP"' >/dev/null 2>&1
}

# --- record, restart ------------------------------------------------------------------------------
if [ -n "$DB_IP" ] && [ -n "$DEV" ]; then
  tcpdump -i "$DEV" -nn -U -w "$WORK/wire.pcap" "host $DB_IP" >/dev/null 2>&1 &
  CAP_PID=$!
  sleep 1
fi
HAVE_WG=0
systemctl cat wg-quick@wg0.service >/dev/null 2>&1 && [ -e /etc/wireguard/wg0.conf ] && HAVE_WG=1
[ "$HAVE_WG" = 0 ] || systemctl restart wg-quick@wg0.service >/dev/null 2>&1
systemctl restart shop.service >/dev/null 2>&1

# --- WireGuard -----------------------------------------------------------------------------------
WG_UP=0
ip -4 -o addr show dev wg0 2>/dev/null | grep -q " $WEB1_TUN/" && WG_UP=1
check "the WireGuard interface wg0 on web1 is up with the address $WEB1_TUN (also after the check restarted it)" \
  "[ $WG_UP = 1 ]"
[ "$HAVE_WG" = 1 ] || info "web1 has no /etc/wireguard/wg0.conf for wg-quick@wg0 yet"
check "the tunnel starts at boot on web1 (wg-quick@wg0 is enabled)" \
  'test "$(systemctl is-enabled wg-quick@wg0 2>/dev/null)" = enabled'
KEY=$(wg show wg0 private-key 2>/dev/null)
KEY_FILES=
[ -n "$KEY" ] && KEY_FILES=$(grep -rlsF -- "$KEY" /etc /root /home /opt /srv /tmp /var/tmp /var/backups /usr/local 2>/dev/null)
OPEN_FILES=
while read -r f; do
  [ -n "$f" ] || continue
  if [ "$(stat -c %u "$f")" != 0 ] || [ $((0$(stat -c %a "$f") & 077)) != 0 ]; then
    OPEN_FILES="$OPEN_FILES $f ($(stat -c '%U, %a' "$f"))"
  fi
done <<<"$KEY_FILES"
check "web1's private key is kept in files that only root can read" \
  "[ -n '$KEY_FILES' ] && [ -z '$OPEN_FILES' ]"
[ -z "$OPEN_FILES" ] || info "others can read web1's private key in:$OPEN_FILES (chmod 600, owned by root)"

# --- the shop ------------------------------------------------------------------------------------
# A restarted shop needs 20-60 s. It also restarts by itself every 10 s while it can't reach its
# database, so wait while it is starting or waiting to start again.
DEADLINE=$((SECONDS + 180))
READY=0
while [ "$SECONDS" -lt "$DEADLINE" ]; do
  if ready; then
    READY=1
    break
  fi
  case "$(systemctl is-active shop.service 2>/dev/null)" in active | activating | reloading) ;; *) break ;; esac
  sleep 2
done
check "the shop on web1 is ready again after the check restarted the tunnel and the shop (it reaches its database)" \
  "[ $READY = 1 ]"
[ "$READY" = 1 ] || info "shop.service is $(systemctl is-active shop.service 2>/dev/null): journalctl -u shop -n 30"
# Some more requests that reach the database, through whatever path the shop uses.
for _ in 1 2 3 4 5; do
  ready
  sleep 1
done

# Handshake: within the last 2 minutes, with the peer at db's normal address.
NOW=$(date +%s)
HS=0
PEER_AT_DB=0
while read -r _ ts; do
  [ -n "$ts" ] && [ "$ts" -gt $((NOW - 120)) ] && HS=1
done < <(wg show wg0 latest-handshakes 2>/dev/null)
while read -r _ ep; do
  [ "${ep%:*}" = "$DB_IP" ] && PEER_AT_DB=1
done < <(wg show wg0 endpoints 2>/dev/null)
check "web1 and db made a WireGuard handshake in the last 2 minutes (each one knows the other's public key)" \
  "[ $HS = 1 ] && [ $PEER_AT_DB = 1 ]"
if [ "$WG_UP" = 1 ] && [ "$HS" = 0 ]; then
  info "no handshake: compare the public keys on both sides (sudo wg show on db and web1), and the Endpoint (db:$WG_PORT). After a computer restart the machines get new addresses: a firewall rule on db with web1's old address no longer matches"
elif [ "$HS" = 1 ] && [ "$PEER_AT_DB" = 0 ]; then
  info "web1's peer is not at db's address $DB_IP: $(wg show wg0 endpoints 2>/dev/null | awk '{print $2}' | xargs)"
fi

# The shop's own TCP connections to port 5432.
PID=$(systemctl show -p MainPID --value shop.service 2>/dev/null)
CONNS=
[ -n "$PID" ] && [ "$PID" != 0 ] &&
  CONNS=$(ss -tnpH state established '( dport = :5432 )' 2>/dev/null | grep "pid=$PID," | awk '{print $4}' | sed 's/:5432$//; s/^\[//; s/\]$//; s/^::ffff://' | sort -u | xargs)
check "the shop's database connections go to db's tunnel address $DB_TUN, and to no other address" \
  "[ '$CONNS' = '$DB_TUN' ]"
[ -z "$CONNS" ] || [ "$CONNS" = "$DB_TUN" ] || info "the shop is connected to: $CONNS (port 5432). Its settings are in /etc/shop/shop.env"

# What went over the normal network card.
[ -z "$CAP_PID" ] || { kill "$CAP_PID" 2>/dev/null; wait "$CAP_PID" 2>/dev/null; CAP_PID=; }
# Direct PostgreSQL connections over the normal card (their first packet, SYN). The shop was restarted
# while recording, so each of its connections starts here. Connections closed before the check can
# still send their last packets for a while; they don't count.
PLAIN=$(tcpdump -nn -r "$WORK/wire.pcap" 'tcp dst port 5432 and tcp[tcpflags] & tcp-syn != 0' 2>/dev/null | wc -l)
WG=$(tcpdump -nn -r "$WORK/wire.pcap" "udp port $WG_PORT" 2>/dev/null | wc -l)
check "on web1's network card $DEV, the check saw WireGuard packets to db and no direct PostgreSQL connection (TCP 5432)" \
  "[ -s '$WORK/wire.pcap' ] && [ '$PLAIN' = 0 ] && [ '$WG' -gt 0 ]"
info "recorded on $DEV while the shop restarted: $PLAIN new PostgreSQL connections, $WG WireGuard packets"

# --- db's normal address -------------------------------------------------------------------------
check "from web1, PostgreSQL on db's normal address ($DB_IP:5432) can't be reached" \
  "[ -n '$DB_IP' ] && ! timeout 3 bash -c 'exec 3<>\"/dev/tcp/\$1/5432\"' _ '$DB_IP'"
finish
