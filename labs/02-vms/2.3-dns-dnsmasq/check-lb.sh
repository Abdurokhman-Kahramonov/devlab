#!/usr/bin/env bash
# Lab 2.3 check on lb. Commands are single-quoted on purpose (they run later, in check()).
# shellcheck disable=SC2016
# shellcheck source=/dev/null
source /opt/devlab/lib/check.sh

# lb's address on the lab network, the one web1 sends its questions to (not 127.0.0.1).
LB_IP=$(ip -4 -o addr show scope global | awk '{print $4}' | cut -d/ -f1 | head -n 1)
# web1's address as devlab wrote it into its block of /etc/hosts at Start (the engine's list of
# lab machines; lb has no other way to know it).
WEB1_IP=$(sed -n '/^# BEGIN devlab$/,/^# END devlab$/p' /etc/hosts |
  awk '$2 == "web1" {print $1; exit}')
WORK=$(mktemp -d)
# A fresh unknown name each time, so no cache can answer it.
NOPE=nope-$RANDOM$RANDOM.lab.internal
export LB_IP WEB1_IP WORK NOPE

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

check "dnsmasq is enabled (starts at boot) and running" \
  'test "$(systemctl is-enabled dnsmasq 2>/dev/null)" = enabled && systemctl is-active --quiet dnsmasq'
# Keeping systemd-resolved is part of the task. The socket on 127.0.0.53:53 must be its own: a
# dnsmasq on the wildcard address would answer there too once resolved's listener is switched off.
# resolved answers "localhost" itself, so the lookup needs no network.
check "systemd-resolved still listens on 127.0.0.53 and answers lb's own lookups (no fight over port 53)" \
  'systemctl is-active --quiet systemd-resolved \
    && ss -lunpH "sport = :53" | awk "\$4 ~ /^127\\.0\\.0\\.53(%lo)?:53\$/" | grep -q "\"systemd-resolve\"" \
    && dig +short +time=2 +tries=1 @127.0.0.53 localhost A | grep -qx 127.0.0.1'

if [ -z "$LB_IP" ]; then
  check "dnsmasq answers on lb's network address (devlab could not find lb's address)" 'false'
  finish
fi
if [ -n "$WEB1_IP" ]; then
  # Only addresses count (dig prints its errors on stdout), and all of them: the answer must be
  # exactly web1's address, not a list that happens to end with it.
  WEB1_ANSWER=$(dig +short +time=2 +tries=1 @"$LB_IP" web1.lab.internal A 2>/dev/null |
    grep -E '^[0-9.]+$' | sort -u | paste -sd ' ')
  export WEB1_ANSWER
  # dnsmasq reads /etc/hosts when it starts; devlab rewrites the file when addresses change.
  case " $WEB1_ANSWER " in
    "  " | " $WEB1_IP ") ;;
    *" $WEB1_IP "*) info "dnsmasq answered web1.lab.internal with several addresses ($WEB1_ANSWER); only web1's own, $WEB1_IP, is right: look for another web1 line in lb's /etc/hosts or an address= line for it" ;;
    *) info "dnsmasq answered web1.lab.internal with $WEB1_ANSWER, but web1 is now $WEB1_IP: the machines got new addresses; restart dnsmasq so it reads /etc/hosts again (see the README)" ;;
  esac
  check "dnsmasq on lb's address ($LB_IP) answers web1.lab.internal with web1's address ($WEB1_IP)" \
    'test "$WEB1_ANSWER" = "$WEB1_IP"'
else
  check "dnsmasq answers web1.lab.internal (devlab could not find web1 in lb's /etc/hosts block)" \
    'false'
fi
# The alias, asked on lb itself. A CNAME line may come first; the addresses must be exactly lb's.
check "dnsmasq on lb's address answers shop.lab.internal with lb's address ($LB_IP)" \
  'test "$(dig +short +time=2 +tries=1 @"$LB_IP" shop.lab.internal A 2>/dev/null |
    grep -E "^[0-9.]+\$" | sort -u | paste -sd " ")" = "$LB_IP"'

# While lb answers the unknown name, tcpdump records every DNS question lb sends to any other
# server (dnsmasq's upstream is usually systemd-resolved on 127.0.0.53). The name must not be among
# them. Watching the traffic accepts any config that keeps the domain local.
timeout 15 tcpdump -i any -n -l -A "dst port 53 and not dst host $LB_IP" \
  >"$WORK/forwarded.txt" 2>"$WORK/tcpdump.err" &
TCPDUMP_PID=$!
for _ in $(seq 50); do
  grep -q 'listening on' "$WORK/tcpdump.err" && break
  sleep 0.1
done
if ! grep -q 'listening on' "$WORK/tcpdump.err"; then
  info "devlab could not watch lb's DNS traffic (tcpdump didn't start), so it can't tell whether lb passes questions on"
fi
dig +time=3 +tries=1 @"$LB_IP" "$NOPE" A >"$WORK/dig.txt" 2>&1 || true
# Give a forwarded question time to show up.
sleep 1
stop_tcpdump

check "lb answers an unknown name (nope.lab.internal) with NXDOMAIN (\"no such name\")" \
  'grep -q "status: NXDOMAIN" "$WORK/dig.txt"'
check "lb doesn't pass lab.internal questions on to another DNS server" \
  'grep -q "status: " "$WORK/dig.txt" && grep -q "listening on" "$WORK/tcpdump.err" \
    && ! grep -aqi "${NOPE%%.*}" "$WORK/forwarded.txt"'
trap - EXIT
cleanup
finish
