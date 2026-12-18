#!/usr/bin/env bash
# Lab 8.1 check on web1. It restarts the tunnel and then the shop, and records web1's normal
# network card (the one that leads to db) while the shop connects to its database and answers a few
# readiness requests (each one asks the database). Then it reads what happened: the handshake, the
# shop's connections, and what went over the wire. It also tries PostgreSQL on db's normal address.
# It does nothing when db's address in /etc/hosts isn't db's any more (devlab_peer_ip).
# Nothing is changed for good; the capture file is removed. Check can be clicked again.
# shellcheck source=/dev/null
source /opt/devlab/lib/check.sh
# shellcheck source=/dev/null
source /opt/devlab/lib/peer.sh

DB_TUN=10.99.0.1
WEB1_TUN=10.99.0.2
WG_PORT=51820
# On success devlab_peer_ip prints only the address, on failure only the message for the learner.
if ! DB_IP=$(devlab_peer_ip db 2>&1); then
  check "devlab knows where db is (its address in /etc/hosts is a machine next to web1 that answers on port 22)" 'false'
  info "$DB_IP"
  finish
fi
DEV=$(ip -4 route get "$DB_IP" 2>/dev/null | grep -o 'dev [^ ]*' | head -n 1 | cut -d' ' -f2)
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
# handshake_since <epoch>: 0 when some peer made a handshake after that moment.
handshake_since() {
  local _ ts
  while read -r _ ts; do
    [ -n "$ts" ] && [ "$ts" -gt "$1" ] && return 0
  done < <(wg show wg0 latest-handshakes 2>/dev/null)
  return 1
}

# --- record, restart ------------------------------------------------------------------------------
if [ -n "$DEV" ]; then
  tcpdump -i "$DEV" -nn -U -w "$WORK/wire.pcap" "host $DB_IP" >/dev/null 2>&1 &
  CAP_PID=$!
  sleep 1
fi
# A boot reads the unit files as they are on disk.
systemctl daemon-reload
STARTED=$(date +%s)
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
ENABLED=0
[ "$(systemctl is-enabled wg-quick@wg0 2>/dev/null)" = enabled ] && ENABLED=1
check "the tunnel starts at boot on web1 (wg-quick@wg0 is enabled)" "[ $ENABLED = 1 ]"
KEY=$(wg show wg0 private-key 2>/dev/null)
KEY_FILES=
# The key goes to grep on stdin, not on its command line (which every user can read in ps).
[ -n "$KEY" ] && KEY_FILES=$(grep -rlsF -f - /etc /root /home /opt /srv /tmp /var/tmp /var/backups /usr/local <<<"$KEY" 2>/dev/null)
OPEN_FILES=
while read -r f; do
  [ -n "$f" ] || continue
  if [ "$(stat -c %u "$f")" != 0 ] || [ $((0$(stat -c %a "$f") & 077)) != 0 ]; then
    OPEN_FILES="$OPEN_FILES $f ($(stat -c '%U, %a' "$f"))"
  fi
done <<<"$KEY_FILES"
# Only a flag goes into check(): file names are the learner's and are shown with info alone.
KEY_OK=0
[ -n "$KEY_FILES" ] && [ -z "$OPEN_FILES" ] && KEY_OK=1
check "web1's private key is kept in files that only root can read" "[ $KEY_OK = 1 ]"
[ -z "$OPEN_FILES" ] || info "others can read web1's private key in:$OPEN_FILES (chmod 600, owned by root)"

# --- the shop ------------------------------------------------------------------------------------
# A restarted shop needs 20-60 s. It also restarts by itself every 10 s while it can't reach its
# database, so wait while it is starting or waiting to start again; but when web1 has a tunnel, not
# longer than 30 s while it has made no handshake since its restart (the shop can't get through then).
# Without PersistentKeepalive WireGuard only shakes hands when something is sent, so the check sends
# one ping through the tunnel before it gives up.
DEADLINE=$((SECONDS + 180))
NO_HS_DEADLINE=$((SECONDS + 30))
READY=0
while [ "$SECONDS" -lt "$DEADLINE" ]; do
  if ready; then
    READY=1
    break
  fi
  case "$(systemctl is-active shop.service 2>/dev/null)" in active | activating | reloading) ;; *) break ;; esac
  if [ "$HAVE_WG" = 1 ] && [ "$SECONDS" -ge "$NO_HS_DEADLINE" ] && ! handshake_since "$STARTED"; then
    ping -c 1 -W 2 "$DB_TUN" >/dev/null 2>&1
    handshake_since "$STARTED" || break
  fi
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
HS=0
handshake_since "$(($(date +%s) - 120))" && HS=1
PEER_AT_DB=0
while read -r _ ep; do
  [ "${ep%:*}" = "$DB_IP" ] && PEER_AT_DB=1
done < <(wg show wg0 endpoints 2>/dev/null)
check "web1 and db made a WireGuard handshake in the last 2 minutes, with db at its address $DB_IP (each one knows the other's public key)" \
  "[ $HS = 1 ] && [ $PEER_AT_DB = 1 ]"
if [ "$WG_UP" = 1 ] && [ "$HS" = 0 ]; then
  info "no handshake: compare the public keys on both sides (sudo wg show on db and web1), and the Endpoint (db:$WG_PORT). If a machine got a new address after a restart, db's firewall rule with web1's old address no longer matches: update it (getent hosts web1)"
elif [ "$HS" = 1 ] && [ "$PEER_AT_DB" = 0 ]; then
  info "web1's peer is not at db's address $DB_IP: $(wg show wg0 endpoints 2>/dev/null | awk '{print $2}' | xargs)"
fi
if [ "$HS" = 1 ] && [ "$READY" = 0 ]; then
  info "the tunnel works, but the shop doesn't reach PostgreSQL through it: try ping 10.99.0.1 from web1, check AllowedIPs on both sides, and db's ufw rule that lets 5432 in on wg0"
fi

# The shop's own TCP connections to port 5432.
PID=$(systemctl show -p MainPID --value shop.service 2>/dev/null)
CONNS=
[ -n "$PID" ] && [ "$PID" != 0 ] &&
  CONNS=$(ss -tnpH state established '( dport = :5432 )' 2>/dev/null | grep "pid=$PID," | awk '{print $4}' | sed 's/:5432$//; s/^\[//; s/\]$//; s/^::ffff://' | sort -u | xargs)
CONNS_OK=0
[ "$CONNS" = "$DB_TUN" ] && CONNS_OK=1
check "the shop's database connections go to db's tunnel address $DB_TUN, and to no other address" "[ $CONNS_OK = 1 ]"
[ -z "$CONNS" ] || [ "$CONNS" = "$DB_TUN" ] || info "the shop is connected to: $CONNS (port 5432). Its settings are in /etc/shop/shop.env"

# What went over the normal network card.
[ -z "$CAP_PID" ] || { kill "$CAP_PID" 2>/dev/null; wait "$CAP_PID" 2>/dev/null; CAP_PID=; }
# Direct PostgreSQL connections over the normal card (their first packet, SYN). The shop was restarted
# while recording, so each of its connections starts here. Connections closed before the check can
# still send their last packets for a while; they don't count.
PLAIN=$(tcpdump -nn -r "$WORK/wire.pcap" 'tcp dst port 5432 and tcp[tcpflags] & tcp-syn != 0' 2>/dev/null | wc -l)
WG=$(tcpdump -nn -r "$WORK/wire.pcap" "udp port $WG_PORT" 2>/dev/null | wc -l)
WIRE_OK=0
[ -s "$WORK/wire.pcap" ] && [ "$PLAIN" = 0 ] && [ "$WG" -gt 0 ] && WIRE_OK=1
check "on web1's network card $DEV, the check saw WireGuard packets to db and no direct PostgreSQL connection (TCP 5432)" \
  "[ $WIRE_OK = 1 ]"
info "recorded on $DEV while the shop restarted: $PLAIN new PostgreSQL connections, $WG WireGuard packets"

# --- db's normal address -------------------------------------------------------------------------
REACHED=0
# shellcheck disable=SC2016 # $1/$2 expand in the inner bash, on purpose
timeout 3 bash -c 'exec 3<>"/dev/tcp/$1/5432"' _ "$DB_IP" 2>/dev/null && REACHED=1
check "from web1, PostgreSQL on db's normal address ($DB_IP:5432) can't be reached" "[ $REACHED = 0 ]"
finish
