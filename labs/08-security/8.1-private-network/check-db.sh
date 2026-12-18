#!/usr/bin/env bash
# Lab 8.1 check on db, part 1 of 2 (check-db-net.sh is the last script of the check). It stops
# WireGuard and PostgreSQL and starts them again together, the way a boot starts them, so a fix that
# lives only in memory or a server that starts before its tunnel fails. Then it reads what runs: the
# tunnel, the private key's files, the addresses PostgreSQL listens on, pg_hba.conf and the
# firewall, and tries one login from db's own tunnel address. Last, it adds a packet counter
# (nftables table inet devlab_81, behind every firewall rule) that check-db-net.sh reads and
# removes: it counts the WireGuard packets from lb and web1 that got past the firewall, and lb's
# connections to port 22 (lb's part of the check makes one, so a count of 0 means it didn't run).
# Check can be clicked again.
# Commands for check() and bash -c are single-quoted on purpose: they expand later (SC2016).
# shellcheck disable=SC2016
# shellcheck source=/dev/null
source /opt/devlab/lib/check.sh
# shellcheck source=/dev/null
source /opt/devlab/lib/postgres.sh
# shellcheck source=/dev/null
source /opt/devlab/lib/peer.sh

LAB=8.1-private-network
STATE=/var/lib/devlab/$LAB
DB_TUN=10.99.0.1
WEB1_TUN=10.99.0.2
WG_PORT=51820
sql() { devlab_pg_sql "$@" 2>/dev/null; }
nft delete table inet devlab_81 >/dev/null 2>&1 || true

# --- restart, as at boot -------------------------------------------------------------------------
# A boot reads the unit files as they are on disk.
systemctl daemon-reload
CLUSTER=$(pg_lsclusters -h 2>/dev/null | awk 'NR == 1 {print $1 "-" $2}')
PG_UNIT=postgresql@${CLUSTER:-16-main}.service
HAVE_WG=0
systemctl cat wg-quick@wg0.service >/dev/null 2>&1 && [ -e /etc/wireguard/wg0.conf ] && HAVE_WG=1
if [ "$HAVE_WG" = 1 ]; then
  systemctl stop "$PG_UNIT" wg-quick@wg0.service >/dev/null 2>&1
  # One transaction, as at boot: systemd orders the two by After=/Before=, else they race.
  systemctl start wg-quick@wg0.service postgresql.service >/dev/null 2>&1
else
  systemctl restart postgresql.service >/dev/null 2>&1
fi
devlab_pg_wait 60 >/dev/null 2>&1

# --- WireGuard -----------------------------------------------------------------------------------
WG_UP=0
ip -4 -o addr show dev wg0 2>/dev/null | grep -q " $DB_TUN/" &&
  [ "$(wg show wg0 listen-port 2>/dev/null)" = "$WG_PORT" ] && WG_UP=1
check "the WireGuard interface wg0 on db is up, with the address $DB_TUN, listening on UDP port $WG_PORT (also after the check restarted it)" \
  "[ $WG_UP = 1 ]"
if [ "$HAVE_WG" = 0 ]; then
  info "db has no /etc/wireguard/wg0.conf for wg-quick@wg0 yet"
elif [ "$WG_UP" = 0 ]; then
  info "after sudo systemctl restart wg-quick@wg0, wg0 is not up as planned: sudo wg show; ip addr show wg0; journalctl -u wg-quick@wg0"
fi
check "the tunnel starts at boot on db (wg-quick@wg0 is enabled)" \
  'test "$(systemctl is-enabled wg-quick@wg0 2>/dev/null)" = enabled'

# The private key in use: every file that holds it must be root's alone (no rights for group or
# others). A key that only lives in memory doesn't survive the restart above.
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
check "db's private key is kept in files that only root can read" "[ $KEY_OK = 1 ]"
[ -z "$OPEN_FILES" ] || info "others can read db's private key in:$OPEN_FILES (chmod 600, owned by root)"

# --- PostgreSQL ----------------------------------------------------------------------------------
RUNNING=0
sql 'select 1' >/dev/null && RUNNING=1
check "PostgreSQL on db is running" "[ $RUNNING = 1 ]"
# Everything that listens on TCP port 5432, by any program.
LISTEN=$(ss -ltnH 'sport = :5432' 2>/dev/null | awk '{print $4}' | sed 's/:5432$//; s/^\[//; s/\]$//; s/%.*//' | sort -u | xargs)
OTHER=
for a in $LISTEN; do
  case "$a" in 127.0.0.1 | ::1 | "$DB_TUN") ;; *) OTHER="$OTHER $a" ;; esac
done
LISTEN_OK=0
[ -z "$OTHER" ] && [[ " $LISTEN " == *" $DB_TUN "* ]] && LISTEN_OK=1
check "PostgreSQL listens only on localhost and the tunnel ($DB_TUN), on no other address of db" "[ $LISTEN_OK = 1 ]"
if [ -n "$OTHER" ]; then
  info "port 5432 on db is open on:$OTHER ('*' or 0.0.0.0 means every address)"
elif [ "$RUNNING" = 1 ] && [[ " $LISTEN " != *" $DB_TUN "* ]]; then
  info "PostgreSQL doesn't listen on $DB_TUN (it listens on: ${LISTEN:-nothing}). If wg0 didn't exist yet when PostgreSQL started, it couldn't use that address: journalctl -u $PG_UNIT"
fi
if [ "$LISTEN_OK" = 0 ] && [ "$RUNNING" = 1 ]; then
  info "listen_addresses = '$(sql "show listen_addresses")', set in $(sql "select coalesce(sourcefile || ', line ' || sourceline, source) from pg_settings where name = 'listen_addresses'")"
fi

# PostgreSQL must wait for the tunnel at boot: ordered after wg-quick@wg0, or allowed to bind an
# address that doesn't exist yet (net.ipv4.ip_nonlocal_bind).
ORDERED=0
systemctl list-dependencies --after --plain "$PG_UNIT" 2>/dev/null | grep -qw 'wg-quick@wg0.service' && ORDERED=1
[ "$(sysctl -n net.ipv4.ip_nonlocal_bind 2>/dev/null)" = 1 ] && ORDERED=1
check "at boot, PostgreSQL starts only after the tunnel ($PG_UNIT comes after wg-quick@wg0)" "[ $ORDERED = 1 ]"
if [ "$ORDERED" = 0 ] && systemctl list-dependencies --after --plain postgresql.service 2>/dev/null | grep -qw 'wg-quick@wg0.service'; then
  info "postgresql.service waits for the tunnel, but it is only a wrapper that does nothing: the server itself is $PG_UNIT (systemctl cat $PG_UNIT)"
fi

# pg_hba.conf: network logins for shop only from web1's tunnel address (or loopback).
OPEN_LINES=$(sql "select string_agg(file_name || ':' || line_number, ', ' order by rule_number)
  from pg_hba_file_rules
  where error is null and type like 'host%' and auth_method <> 'reject'
    and database && array['all', 'shop', 'sameuser', 'samerole']
    and user_name && array['all', 'shop']
    and not (address = '$WEB1_TUN' and netmask = '255.255.255.255')
    and not (address like '127.%' or address = '::1')")
# What the running server does with a login from db's own tunnel address: no rule may match.
PROBE=$( (cd / && runuser -u nobody -- env -i PATH=/usr/bin:/bin \
  PGPASSWORD=devlab-not-the-password PGCONNECT_TIMEOUT=5 \
  psql -X -w -tAc 'select 1' "host=$DB_TUN user=shop dbname=shop sslmode=disable" 2>&1))
LET_IN=0
if [ "$PROBE" = 1 ] || grep -q "password authentication failed" <<<"$PROBE"; then LET_IN=1; fi
HBA_OK=0
[ "$RUNNING" = 1 ] && [ -z "$OPEN_LINES" ] && [ "$LET_IN" = 0 ] && HBA_OK=1
check "pg_hba.conf lets shop in over the network only from web1's tunnel address $WEB1_TUN" "[ $HBA_OK = 1 ]"
[ -z "$OPEN_LINES" ] || info "these pg_hba.conf rules let shop in from other addresses: $OPEN_LINES"
[ "$LET_IN" = 0 ] || info "a login as shop from $DB_TUN (db's own tunnel address, not web1's) was not refused by pg_hba.conf"

# --- firewall ------------------------------------------------------------------------------------
UFW=$(ufw status verbose 2>/dev/null)
ACTIVE=0
grep -q '^Status: active' <<<"$UFW" && ACTIVE=1
DENY=0
grep -Eq '^Default: (deny|reject) \(incoming\)' <<<"$UFW" && DENY=1
check "ufw on db is active, starts at boot and denies incoming connections by default" \
  "[ $ACTIVE = 1 ] && [ $DENY = 1 ] && grep -q '^ENABLED=yes' /etc/ufw/ufw.conf"
if [ "$ACTIVE" = 1 ] && [ "$DENY" = 0 ]; then
  info "ufw on db: $(grep '^Default:' <<<"$UFW")"
elif [ "$ACTIVE" = 1 ] && ! grep -q '^ENABLED=yes' /etc/ufw/ufw.conf; then
  info "ufw on db is active now, but won't start at boot (sudo ufw enable sets it)"
fi

# --- the counter for check-db-net.sh -------------------------------------------------------------
# A base chain on the input hook with the highest priority runs after every firewall's chains: a
# packet a firewall dropped never reaches it. It only counts; its policy is accept. Only for
# addresses that are lb and web1 today (devlab_peer_ip); else check-db-net.sh finds no counter.
LB_IP=$(devlab_peer_ip lb 2>/dev/null)
WEB1_IP=$(devlab_peer_ip web1 2>/dev/null)
if [ -z "$LB_IP" ] || [ -z "$WEB1_IP" ]; then
  info "devlab can't trust the addresses of lb and web1 in /etc/hosts: $DEVLAB_PEER_HINT"
else
  install -d -m 700 "$STATE"
  nft -f - <<EOF 2>/dev/null || info "devlab could not add its packet counter (nftables)"
table inet devlab_81 {
  chain count {
    type filter hook input priority 2147483647; policy accept;
    ip saddr $LB_IP udp dport $WG_PORT counter comment "lb"
    ip saddr $WEB1_IP udp dport $WG_PORT counter comment "web1"
    ip saddr $LB_IP tcp dport 22 counter comment "lb-ssh"
  }
}
EOF
fi
finish
