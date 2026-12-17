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
# One line per leftover: the port, then the program. Lines for 22 and 8080 are ignored.
words() {
  case "$1" in
    redis) echo 'redis' ;;
    actuator) echo 'actuator|shop|spring|tomcat' ;;
    jdwp) echo 'jdwp|debug' ;;
    http.server) echo 'python|http\.server|simplehttp' ;;
  esac
}
RIGHT=0
WRONG=()
if [ -f "$ANSWERS" ]; then
  for kind in redis actuator jdwp http.server; do
    line=$(tr '[:upper:]' '[:lower:]' <"$ANSWERS" | grep -E "^[[:space:]]*${PORT_OF[$kind]}([^0-9]|$)" | head -n 1)
    if [ -n "$line" ] && grep -Eq "$(words "$kind")" <<<"${line#*"${PORT_OF[$kind]}"}"; then
      RIGHT=$((RIGHT + 1))
    elif [ -n "$line" ]; then
      WRONG+=("${PORT_OF[$kind]}")
    fi
  done
  EXTRA=$(grep -Eo '^[[:space:]]*[0-9]+' "$ANSWERS" | tr -d ' \t' | sort -u |
    awk -v ports=" ${PORT_OF[*]} 22 8080 " 'index(ports, " " $1 " ") == 0' | xargs)
fi
# shellcheck disable=SC2088 # a message, not a path
check "~/answers/ports.txt on web1 names each unexpected port with the program behind it" \
  "[ $RIGHT = 4 ] && [ -z '${EXTRA:-}' ]"
if [ ! -f "$ANSWERS" ]; then
  info "write ~/answers/ports.txt on web1: one line per unexpected port, the port first, then its program"
else
  info "$RIGHT of 4 leftovers named right"
  [ "${#WRONG[@]}" = 0 ] || info "the program named for port(s) ${WRONG[*]} is not the one behind it"
  [ -z "${EXTRA:-}" ] || info "port(s) $EXTRA are not leftovers of web1"
fi

# --- fail2ban -------------------------------------------------------------------------------------
check "fail2ban runs and starts at boot" \
  'systemctl is-active --quiet fail2ban && test "$(systemctl is-enabled fail2ban 2>/dev/null)" = enabled'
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
check "the sshd jail counts failed logins over at least 10 minutes (findtime)" \
  "[[ '$FINDTIME' =~ ^[0-9]+\$ ]] && [ '$FINDTIME' -ge 600 ]"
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
if [ -n "$LB_IP" ] && covers "$LB_IP"; then
  info "ignoreip also covers lb's address $LB_IP, so lb can never be banned: name devlab's address alone, not a whole network"
fi

# lb's test must start without a ban left from an interrupted check.
[ -z "$LB_IP" ] || fail2ban-client set sshd unbanip "$LB_IP" >/dev/null 2>&1
finish
