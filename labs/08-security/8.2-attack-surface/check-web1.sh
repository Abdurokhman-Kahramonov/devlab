#!/usr/bin/env bash
# Lab 8.2 check on web1, part 1 (lb's check and check-web1-ban.sh come next). It restarts the
# leftovers' services that still run, starts for a moment those that are stopped but would start at
# boot, and then looks at what listens outside localhost. It restarts fail2ban, so only settings on
# disk count, and reads its sshd jail. It lifts a ban of lb that an interrupted check left, so lb's
# test starts clean. Services it started only to look at them are stopped again (trap).
# Check can be clicked again.
# Commands for check() and bash -c are single-quoted on purpose: they expand later (SC2016).
# shellcheck disable=SC2016
# shellcheck source=/dev/null
source /opt/devlab/lib/check.sh

LAB=8.2-attack-surface
STATE=/var/lib/devlab/$LAB
ANSWERS=/home/learner/answers/ports.txt
LB_IP=$(getent ahostsv4 lb | awk 'NR == 1 {print $1}')
DEVLAB_IP=${SSH_CONNECTION%% *}
declare -A PORT_OF
while read -r kind port; do PORT_OF[$kind]=$port; done <"$STATE/ports" 2>/dev/null
STARTED=()
cleanup() {
  local u
  for u in "${STARTED[@]}"; do systemctl stop "$u" >/dev/null 2>&1; done
}
trap cleanup EXIT

if [ "${#PORT_OF[@]}" != 4 ]; then
  check "devlab's notes from setup are there (click Reset to make them again)" 'false'
  finish
fi

# --- the leftovers, restarted ---------------------------------------------------------------------
# A boot reads the unit files as they are on disk.
systemctl daemon-reload
for u in redis-server shop-staging share-backups; do
  systemctl cat "$u.service" >/dev/null 2>&1 || continue
  if systemctl is-active --quiet "$u"; then
    systemctl restart "$u" >/dev/null 2>&1
  elif [ "$(systemctl is-enabled "$u" 2>/dev/null)" = enabled ]; then
    # Stopped, but it would start at boot: see where it would listen.
    systemctl start "$u" >/dev/null 2>&1 && STARTED+=("$u")
  fi
done
# The shop's HTTP port opens 20-60 s after its start (its debug port at once). Wait for a port of it
# that isn't the debug port, while it runs.
for _ in $(seq 120); do
  systemctl is-active --quiet shop-staging 2>/dev/null || break
  PID=$(systemctl show -p MainPID --value shop-staging 2>/dev/null)
  ss -ltnpH 2>/dev/null | grep "pid=$PID," | awk '{print $4}' | grep -vq ":${PORT_OF[jdwp]}\$" && break
  sleep 1
done
sleep 2

# Listening TCP sockets outside loopback: "<port> <program>" per line.
outside() {
  ss -ltnpH 2>/dev/null | awk '{
    addr = $4; port = addr; sub(/.*:/, "", port); host = substr(addr, 1, length(addr) - length(port) - 1)
    if (host ~ /^(127\.|\[::1\]|::1|\[::ffff:127\.)/) next
    prog = "?"; if (match($0, /users:\(\("[^"]+"/)) prog = substr($0, RSTART + 9, RLENGTH - 10)
    print port, prog
  }' | sort -u
}
OPEN=0
for kind in redis actuator jdwp http.server; do
  port=${PORT_OF[$kind]}
  if outside | awk -v p="$port" '$1 == p' | grep -q .; then OPEN=$((OPEN + 1)); fi
done
# The same programs moved to another port count too.
MOVED=$(outside | awk -v ports=" ${PORT_OF[*]} " 'index(ports, " " $1 " ") == 0 && $2 ~ /^(redis-server|java|python3?)$/' | wc -l)
check "every leftover is closed at the source: none listens on web1's network addresses any more, also after the check restarted their services" \
  "[ $OPEN = 0 ] && [ $MOVED = 0 ]"
[ "$OPEN" = 0 ] || info "$OPEN of the 4 leftovers still listen outside localhost (sudo ss -ltnp on web1)"
[ "$MOVED" = 0 ] || info "a leftover program listens outside localhost on another port now: $(outside | awk -v ports=" ${PORT_OF[*]} " 'index(ports, " " $1 " ") == 0 && $2 ~ /^(redis-server|java|python3?)$/ {print $1 " (" $2 ")"}' | xargs)"
[ "${#STARTED[@]}" = 0 ] || info "the check started ${STARTED[*]} for a moment (stopped, but enabled at boot) and stops it again"
check "go-hello still runs on port 8080 for lb" 'curl -fs -m 5 http://127.0.0.1:8080/ >/dev/null'

# --- your answers ---------------------------------------------------------------------------------
# One line per leftover: the port, then what runs there. A list marker (-, *, 1., 1)) and an address
# in front of the port (web1:PORT) are fine. Lines for 22 and 8080 are ignored; lines for any other
# port count as wrong. The two Java ports must say which is which.
said() {
  case "$1" in
    redis) grep -Eq 'redis' ;;
    actuator) grep -E 'actuator|spring|tomcat|http|web|shop|staging' | grep -Evq 'jdwp|debug' ;;
    jdwp) grep -Eq 'jdwp|debug' ;;
    http.server) grep -Eq 'python|http\.server|simplehttp|share|backup' ;;
  esac
}
# Normalised answers: "<port> <rest>", lower case.
normalised() {
  tr '[:upper:]' '[:lower:]' <"$ANSWERS" |
    sed -E 's/^[[:space:]]*([-*]|[0-9]+[.)])[[:space:]]+//; s/^[[:space:]]*//; s/^[^[:space:]:]*:([0-9])/\1/' |
    sed -nE 's#^([0-9]+)(/tcp)?([^0-9].*|)$#\1 \3#p'
}
RIGHT=0
WRONG=()
LISTED=0
EXTRA=
if [ -f "$ANSWERS" ]; then
  for kind in redis actuator jdwp http.server; do
    line=$(normalised | awk -v p="${PORT_OF[$kind]}" '$1 == p' | head -n 1)
    [ -n "$line" ] || continue
    LISTED=$((LISTED + 1))
    if said "$kind" <<<"${line#* }"; then
      RIGHT=$((RIGHT + 1))
    else
      WRONG+=("${PORT_OF[$kind]}")
    fi
  done
  EXTRA=$(normalised | awk '{print $1}' | sort -un |
    awk -v ports=" ${PORT_OF[*]} 22 8080 " 'index(ports, " " $1 " ") == 0' | xargs)
fi
ANSWERS_OK=0
[ "$RIGHT" = 4 ] && [ -z "$EXTRA" ] && ANSWERS_OK=1
# shellcheck disable=SC2088 # a message, not a path
check "~/answers/ports.txt on web1 names each unexpected port with what runs there (for the two Java ports: which is the HTTP/Actuator port and which the debug/JDWP port), and no other port" \
  "[ $ANSWERS_OK = 1 ]"
if [ ! -f "$ANSWERS" ]; then
  info "write ~/answers/ports.txt on web1: one line per unexpected port, the port first, then what runs there"
else
  info "$RIGHT of 4 leftovers named right"
  [ "$LISTED" != 0 ] || info "no line starts with a leftover's port: each line starts with the port number"
  [ "${#WRONG[@]}" = 0 ] || info "the line for port(s) ${WRONG[*]} doesn't say what runs there"
  [ -z "$EXTRA" ] || info "port(s) $EXTRA are not leftovers of web1"
fi

# --- fail2ban -------------------------------------------------------------------------------------
F2B_ON=0
systemctl is-active --quiet fail2ban && [ "$(systemctl is-enabled fail2ban 2>/dev/null)" = enabled ] && F2B_ON=1
check "fail2ban runs and starts at boot" "[ $F2B_ON = 1 ]"
JAIL=0
if systemctl is-active --quiet fail2ban; then
  systemctl restart fail2ban >/dev/null 2>&1
  for _ in $(seq 30); do
    fail2ban-client status sshd >/dev/null 2>&1 && JAIL=1 && break
    sleep 1
  done
fi
check "fail2ban's sshd jail is on (also after the check restarted fail2ban)" "[ $JAIL = 1 ]"
FINDTIME=$(fail2ban-client get sshd findtime 2>/dev/null)
FIND_OK=0
[[ $FINDTIME =~ ^[0-9]+$ ]] && [ "$FINDTIME" -ge 600 ] && FIND_OK=1
check "the sshd jail counts failed logins over at least 10 minutes (findtime)" "[ $FIND_OK = 1 ]"
[ -z "$FINDTIME" ] || info "findtime is $FINDTIME s"

# ignoreip: does it cover the address devlab's own SSH session comes from?
IGNORED=$(fail2ban-client get sshd ignoreip 2>/dev/null | sed -n 's/^[|`]- *//p')
covers() {
  python3 - "$1" "$IGNORED" <<'PY' 2>/dev/null
import ipaddress, sys
ip = ipaddress.ip_address(sys.argv[1])
for entry in sys.argv[2].split():
    try:
        if ip in ipaddress.ip_network(entry, strict=False):
            sys.exit(0)
    except ValueError:
        pass
sys.exit(1)
PY
}
DEVLAB_OK=0
[ -n "$DEVLAB_IP" ] && covers "$DEVLAB_IP" && DEVLAB_OK=1
check "fail2ban never bans devlab: the address devlab connects from is in the sshd jail's ignoreip" "[ $DEVLAB_OK = 1 ]"
[ -n "$DEVLAB_IP" ] || info "devlab could not tell the address its own session comes from"
# devlab's network: the one of web1's own networks that holds devlab's address.
DEVLAB_NET=$(ip -4 -o addr show scope global 2>/dev/null | awk '{print $4}' | python3 -c '
import ipaddress, sys
ip = ipaddress.ip_address(sys.argv[1])
for a in sys.stdin.read().split():
    n = ipaddress.ip_interface(a).network
    if ip in n:
        print(n)
        break
' "${DEVLAB_IP:-0.0.0.0}" 2>/dev/null)
if [ "$DEVLAB_OK" = 0 ] && [ -n "$DEVLAB_NET" ] && [ -n "$IGNORED" ] &&
  ! python3 -c '
import ipaddress, sys
net = ipaddress.ip_network(sys.argv[1])
ok = False
for e in sys.argv[2].split():
    try:
        ok = ok or ipaddress.ip_network(e, strict=False).overlaps(net)
    except ValueError:
        pass
sys.exit(0 if ok else 1)
' "$DEVLAB_NET" "$IGNORED" 2>/dev/null; then
  info "ignoreip names no address in $DEVLAB_NET, the network devlab connects from. After a computer restart devlab's address may be new: echo \"\$SSH_CLIENT\" in your terminal on web1 shows it"
fi
if [ -n "$LB_IP" ] && covers "$LB_IP"; then
  info "ignoreip also covers lb's address $LB_IP, so lb can never be banned: name devlab's address alone, not a whole network"
fi

# lb's test must start without a ban left from an interrupted check. After its restart fail2ban
# reads the journal again and may ban lb once more for the failed logins of an earlier check, a
# moment after the unban: so wait until it has read it all (its count of failed logins stays the
# same for 3 s), then lift the ban.
if [ -n "$LB_IP" ] && [ "$JAIL" = 1 ]; then
  LAST=
  STILL=0
  for _ in $(seq 20); do
    NOW_FAILED=$(fail2ban-client status sshd 2>/dev/null | awk -F'\t' '/Total failed/ {print $2}')
    if [ "$NOW_FAILED" = "$LAST" ]; then STILL=$((STILL + 1)); else STILL=0; fi
    [ "$STILL" -ge 3 ] && break
    LAST=$NOW_FAILED
    sleep 1
  done
  fail2ban-client set sshd unbanip "$LB_IP" >/dev/null 2>&1
fi
finish
