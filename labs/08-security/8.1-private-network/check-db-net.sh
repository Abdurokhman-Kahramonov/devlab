#!/usr/bin/env bash
# Lab 8.1 check on db, part 2 of 2 (after web1 and lb). It reads the packet counter that
# check-db.sh added (WireGuard packets from lb and from web1 that got past the firewall), and then
# removes it; and it asks PostgreSQL where the shop's connections come from. Check can be clicked
# again.
# shellcheck source=/dev/null
source /opt/devlab/lib/check.sh
# shellcheck source=/dev/null
source /opt/devlab/lib/postgres.sh
# shellcheck source=/dev/null
source /opt/devlab/lib/peer.sh

WEB1_TUN=10.99.0.2
WEB1_IP=$(devlab_peer_ip web1 2>/dev/null)
trap 'nft delete table inet devlab_81 >/dev/null 2>&1 || true' EXIT

# counted <comment>: packets of the counter rule with this comment.
counted() {
  nft list chain inet devlab_81 count 2>/dev/null |
    awk -v c="\"$1\"" '$0 ~ "comment " c {for (i = 1; i < NF; i++) if ($i == "packets") print $(i + 1)}'
}
FROM_LB=$(counted lb)
FROM_WEB1=$(counted web1)
LB_CAME=$(counted lb-ssh)
DROPPED=0
[ "$FROM_LB" = 0 ] && [ "${LB_CAME:-0}" -gt 0 ] && DROPPED=1
check "db's firewall drops WireGuard packets from lb: of the 5 the check sent from lb to UDP port 51820, none got in" \
  "[ $DROPPED = 1 ]"
if [ -z "$FROM_LB" ]; then
  info "devlab's packet counter on db is missing (the first part of the check makes it; see its INFO lines above), so this wasn't measured"
elif [ "${LB_CAME:-0}" = 0 ]; then
  info "not measured: lb's part of the check didn't reach db (see its INFO line above)"
elif [ "$FROM_LB" != 0 ]; then
  info "$FROM_LB of them got past db's firewall: allow UDP 51820 only from web1"
fi
[ -z "$FROM_WEB1" ] || info "WireGuard packets from web1 that got in during the check: $FROM_WEB1"

# db's view of the tunnel: a handshake in the last 2 minutes (as on web1), with the peer at web1's
# normal address.
NOW=$(date +%s)
HS=0
while read -r _ ts; do
  [ -n "$ts" ] && [ "$ts" -gt $((NOW - 120)) ] && HS=1
done < <(wg show wg0 latest-handshakes 2>/dev/null)
AT_WEB1=0
while read -r _ ep; do
  [ -n "$WEB1_IP" ] && [ "${ep%:*}" = "$WEB1_IP" ] && AT_WEB1=1
done < <(wg show wg0 endpoints 2>/dev/null)
check "db sees a handshake from web1 in the last 2 minutes, at web1's address (${WEB1_IP:-unknown})" "[ $HS = 1 ] && [ $AT_WEB1 = 1 ]"
[ -n "$WEB1_IP" ] || info "devlab can't trust web1's address in /etc/hosts: $DEVLAB_PEER_HINT"

# Where the shop's connections come from, as PostgreSQL sees it.
FROM=$(devlab_pg_sql -d shop "select coalesce(string_agg(distinct host(client_addr), ' '), '')
  from pg_stat_activity where usename = 'shop' and client_addr is not null" 2>/dev/null)
FROM_OK=0
[ "$FROM" = "$WEB1_TUN" ] && FROM_OK=1
check "PostgreSQL sees the shop's connections coming from web1's tunnel address $WEB1_TUN, and from nowhere else" \
  "[ $FROM_OK = 1 ]"
[ -n "$FROM" ] || info "no connection of the user shop over the network right now"
[ -z "$FROM" ] || [ "$FROM" = "$WEB1_TUN" ] || info "connections of the user shop come from: $FROM"
finish
