#!/usr/bin/env bash
# Lab 8.1 check on db, part 2 of 2 (after web1 and lb). It reads the packet counter that
# check-db.sh added (WireGuard packets from lb and from web1 that got past the firewall), and then
# removes it; and it asks PostgreSQL where the shop's connections come from. Check can be clicked
# again.
# shellcheck source=/dev/null
source /opt/devlab/lib/check.sh
# shellcheck source=/dev/null
source /opt/devlab/lib/postgres.sh

WEB1_TUN=10.99.0.2
WEB1_IP=$(getent ahostsv4 web1 | awk 'NR == 1 {print $1}')
trap 'nft delete table inet devlab_81 >/dev/null 2>&1 || true' EXIT

# counted <comment>: packets of the counter rule with this comment.
counted() {
  nft list chain inet devlab_81 count 2>/dev/null |
    awk -v c="\"$1\"" '$0 ~ "comment " c {for (i = 1; i < NF; i++) if ($i == "packets") print $(i + 1)}'
}
FROM_LB=$(counted lb)
FROM_WEB1=$(counted web1)
check "db's firewall drops WireGuard packets from lb: of the 5 the check sent from lb to UDP port 51820, none got in" \
  "[ -n '$FROM_LB' ] && [ '$FROM_LB' = 0 ]"
if [ -z "$FROM_LB" ]; then
  info "devlab's packet counter on db is missing (it is made by the first part of the check): click Check again"
elif [ "$FROM_LB" != 0 ]; then
  info "$FROM_LB of them got past db's firewall: allow UDP 51820 only from web1"
fi
[ -z "$FROM_WEB1" ] || info "WireGuard packets from web1 that got in during the check: $FROM_WEB1"

# db's view of the tunnel: a recent handshake, with the peer at web1's normal address.
NOW=$(date +%s)
HS=0
while read -r _ ts; do
  [ -n "$ts" ] && [ "$ts" -gt $((NOW - 180)) ] && HS=1
done < <(wg show wg0 latest-handshakes 2>/dev/null)
AT_WEB1=0
while read -r _ ep; do
  [ "${ep%:*}" = "$WEB1_IP" ] && AT_WEB1=1
done < <(wg show wg0 endpoints 2>/dev/null)
check "db sees a recent handshake from web1, at web1's address ($WEB1_IP)" "[ $HS = 1 ] && [ $AT_WEB1 = 1 ]"

# Where the shop's connections come from, as PostgreSQL sees it.
FROM=$(devlab_pg_sql -d shop "select coalesce(string_agg(distinct host(client_addr), ' '), '')
  from pg_stat_activity where usename = 'shop' and client_addr is not null" 2>/dev/null)
check "PostgreSQL sees the shop's connections coming from web1's tunnel address $WEB1_TUN, and from nowhere else" \
  "[ '$FROM' = '$WEB1_TUN' ]"
[ -n "$FROM" ] || info "no connection of the user shop over the network right now"
[ -z "$FROM" ] || [ "$FROM" = "$WEB1_TUN" ] || info "connections of the user shop come from: $FROM"
finish
