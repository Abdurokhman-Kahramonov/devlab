#!/usr/bin/env bash
# Lab 2.3 check on web1. Commands are single-quoted on purpose (they run later, in check()).
# shellcheck disable=SC2016
# shellcheck source=/dev/null
source /opt/devlab/lib/check.sh

# web1's own address on the lab network (from the interface, the real thing).
WEB1_IP=$(ip -4 -o addr show scope global | awk '{print $4}' | cut -d/ -f1 | head -n 1)
# lb's address as devlab wrote it into its block of /etc/hosts at Start.
LB_IP=$(sed -n '/^# BEGIN devlab$/,/^# END devlab$/p' /etc/hosts |
  awk '$2 == "lb" {print $1; exit}')
WORK=$(mktemp -d)
export WEB1_IP LB_IP WORK

TCPDUMP_PID=
stop_tcpdump() {
  if [ -n "$TCPDUMP_PID" ]; then
    kill "$TCPDUMP_PID" 2>/dev/null || true
    wait "$TCPDUMP_PID" 2>/dev/null || true
    TCPDUMP_PID=
  fi
}
cleanup() {
  stop_tcpdump
  rm -rf "$WORK"
}
trap cleanup EXIT

# The IPv4 addresses a name has, the way programs look it up (getent uses /etc/nsswitch.conf, like
# curl and ssh do), one per line, sorted.
addresses() { getent ahostsv4 "$1" | awk '{print $1}' | sort -u; }

# The names must come from lb's DNS, not from lines added to web1's own /etc/hosts.
HOSTS_FILE_NAMES=$(grep -v '^[[:space:]]*#' /etc/hosts | grep -i 'lab\.internal' || true)
export HOSTS_FILE_NAMES
if [ -n "$HOSTS_FILE_NAMES" ]; then
  info "web1's /etc/hosts lists lab.internal names; they must come from lb's DNS server instead"
fi

# Look both names up while tcpdump records the DNS questions web1 sends to lb, so the answers must
# really come from lb (not from a DNS server of web1's own). lb's dnsmasq answers names from
# /etc/hosts with TTL 0, so nothing caches them; the flush only makes sure.
if [ -n "$LB_IP" ]; then
  timeout 15 tcpdump -i any -n -l -A "dst host $LB_IP and dst port 53" \
    >"$WORK/to-lb.txt" 2>"$WORK/tcpdump.err" &
  TCPDUMP_PID=$!
  for _ in $(seq 50); do
    grep -q 'listening on' "$WORK/tcpdump.err" && break
    sleep 0.1
  done
  if ! grep -q 'listening on' "$WORK/tcpdump.err"; then
    info "devlab could not watch the DNS traffic (tcpdump didn't start), so it can't see whether web1 asks lb"
  fi
fi
resolvectl flush-caches >/dev/null 2>&1 || true
WEB1_ANSWER=$(addresses web1.lab.internal)
SHOP_ANSWER=$(addresses shop.lab.internal)
sleep 1
stop_tcpdump
export WEB1_ANSWER SHOP_ANSWER

# After a computer restart the machines can get new addresses: say what went wrong.
if [ -n "$WEB1_ANSWER" ] && [ -n "$WEB1_IP" ] && [ "$WEB1_ANSWER" != "$WEB1_IP" ]; then
  info "web1.lab.internal resolves to $WEB1_ANSWER, but web1 is now $WEB1_IP: the machines got new addresses; restart dnsmasq on lb so it reads /etc/hosts again (see the README)"
fi
# The DNS servers systemd-resolved uses for lab.internal (the scopes whose domains list it).
LAB_SERVERS=$(resolvectl domain 2>/dev/null | grep -i 'lab\.internal' | cut -d: -f1 |
  while read -r scope; do
    resolvectl dns 2>/dev/null | grep -F "$scope:" | cut -d: -f2-
  done | tr ' ' '\n' | sed -E 's/#.*//; s/:[0-9]+$//' | grep -E '^[0-9.]+$' | sort -u)
if [ -n "$LAB_SERVERS" ] && [ -n "$LB_IP" ] && ! grep -qx "$LB_IP" <<<"$LAB_SERVERS"; then
  info "web1 asks $(echo "$LAB_SERVERS" | paste -sd ' ') about lab.internal, not lb ($LB_IP): put lb's current address in web1's resolved drop-in (after a computer restart lb may have a new one, see the README)"
fi

if [ -n "$WEB1_IP" ]; then
  check "web1.lab.internal resolves on web1 to web1's address ($WEB1_IP), through DNS" \
    'test -z "$HOSTS_FILE_NAMES" && test "$WEB1_ANSWER" = "$WEB1_IP"'
else
  check "web1.lab.internal resolves on web1 (devlab could not find web1's address)" 'false'
fi
if [ -n "$LB_IP" ]; then
  check "shop.lab.internal resolves on web1 to lb's address ($LB_IP), through DNS" \
    'test -z "$HOSTS_FILE_NAMES" && test "$SHOP_ANSWER" = "$LB_IP"'
  check "web1 asks lb's DNS server ($LB_IP) about lab.internal names" \
    'grep -q "listening on" "$WORK/tcpdump.err" && grep -aqi "web1" "$WORK/to-lb.txt" \
      && grep -aqi "shop" "$WORK/to-lb.txt"'
else
  check "shop.lab.internal resolves on web1 (devlab could not find lb in web1's /etc/hosts block)" \
    'false'
fi
check "http://shop.lab.internal/ opened on web1 shows lb's page" \
  'curl -fs -m 5 http://shop.lab.internal/ | grep -q "lb: the front door"'

# A setting made only at runtime (`resolvectl dns`/`resolvectl domain`) works until the next
# reboot. Not a FAIL (the check can't know every place a setting may be saved), only a warning.
if [ -n "$SHOP_ANSWER" ] && [ -L /etc/resolv.conf ] &&
  ! grep -rqis 'lab\.internal' /etc/systemd/resolved.conf /etc/systemd/resolved.conf.d \
    /etc/systemd/network /etc/netplan; then
  info "devlab found no saved setting that mentions lab.internal (a resolved drop-in); a change made only with resolvectl is lost at the next reboot"
fi
trap - EXIT
cleanup
finish
