#!/usr/bin/env bash
# Lab 2.4 check. Commands are single-quoted on purpose (they run later, in check()).
# shellcheck disable=SC2016
# shellcheck source=/dev/null
source /opt/devlab/lib/check.sh

# web1's address on the lab network, the one other machines use (not 127.0.0.1).
WEB1_IP=$(ip -4 -o addr show scope global | awk '{print $4}' | cut -d/ -f1 | head -n 1)
export WEB1_IP

# PIDs of every process of a unit (from its cgroup), one per line.
unit_pids() {
  local cg
  cg=$(systemctl show -p ControlGroup --value "$1.service")
  test -n "$cg" && cat "/sys/fs/cgroup$cg/cgroup.procs" 2>/dev/null
}
# The unit has processes, and none of them runs as root (uid 0).
not_root() {
  local pids pid
  pids=$(unit_pids "$1")
  test -n "$pids" || return 1
  for pid in $pids; do
    test "$(ps -o euid= -p "$pid" | tr -d ' ')" != 0 || return 1
  done
}
# Something listens on PORT, every listening socket is 127.0.0.1:PORT, and it belongs to the unit
# (not to a copy started by hand). Real sockets, whatever the unit file says.
loopback_only() {
  local unit=$1 port=$2 lines pid
  lines=$(ss -ltnpH "sport = :$port")
  test -n "$lines" || return 1
  if awk '{print $4}' <<<"$lines" | grep -qvx "127\.0\.0\.1:$port"; then return 1; fi
  pid=$(grep -o 'pid=[0-9]*' <<<"$lines" | head -n 1 | cut -d= -f2)
  if [ -z "$pid" ] || ! grep -q "/$unit\.service$" "/proc/$pid/cgroup"; then return 1; fi
  curl -fs -m 5 "http://127.0.0.1:$port/health" >/dev/null || return 1
  ! curl -s -m 5 -o /dev/null "http://$WEB1_IP:$port/"
}
# GET PATH through nginx on port 80 with the given Host header.
via_nginx() { curl -fs -m 5 -H "Host: $1" "http://127.0.0.1$2"; }
export -f unit_pids not_root loopback_only via_nginx
# A name no server block claims. nginx gives it to the port's default_server, or else to the first
# block it read (files in name order): without the stock site or a catch-all, that is go's block.
OTHER_HOST=other-$RANDOM.lab.internal
export OTHER_HOST

# Units whose main process the check killed; the EXIT trap starts any that didn't come back, so
# the learner's apps keep running and Check can be clicked again.
KILLED=()
restore_units() {
  local unit
  for unit in "${KILLED[@]}"; do
    if ! systemctl is-active --quiet "$unit.service"; then
      systemctl reset-failed "$unit.service" >/dev/null 2>&1 || true
      systemctl start "$unit.service" >/dev/null 2>&1 || true
      info "$unit.service didn't come back after kill -9; devlab started it again"
    fi
  done
  KILLED=()
}
trap restore_units EXIT

# Kills the unit's main process like a crash would (kill -9) and waits up to 15 s for a new main
# process that answers /health.
restart_test() {
  local unit=$1 port=$2 old pid deadline
  old=$(systemctl show -p MainPID --value "$unit.service")
  if ! systemctl is-active --quiet "$unit.service" || [ "${old:-0}" = 0 ]; then
    check "$unit comes back by itself within 15 s after kill -9 ($unit.service isn't running)" 'false'
    return
  fi
  KILLED+=("$unit")
  kill -9 "$old"
  deadline=$((SECONDS + 15))
  while [ "$SECONDS" -lt "$deadline" ]; do
    pid=$(systemctl show -p MainPID --value "$unit.service")
    if [ "${pid:-0}" != 0 ] && [ "$pid" != "$old" ] \
      && curl -fs -m 2 "http://127.0.0.1:$port/health" | grep -q UP; then
      check "$unit comes back by itself within 15 s after kill -9" 'true'
      return
    fi
    sleep 0.5
  done
  check "$unit comes back by itself within 15 s after kill -9" 'false'
}

for unit in go-hello py-hello; do
  check "$unit.service is enabled (starts at boot) and running" \
    "test \"\$(systemctl is-enabled $unit.service 2>/dev/null)\" = enabled \
      && systemctl is-active --quiet $unit.service"
  check "$unit.service doesn't run as root" "not_root $unit"
done
if [ -n "$WEB1_IP" ]; then
  check "go-hello listens on 127.0.0.1:9001 only (not on web1's address, $WEB1_IP)" \
    'loopback_only go-hello 9001'
  check "py-hello listens on 127.0.0.1:9002 only (not on web1's address, $WEB1_IP)" \
    'loopback_only py-hello 9002'
else
  check "go-hello and py-hello listen on 127.0.0.1 only (devlab could not find web1's address)" \
    'false'
fi
check "the nginx configuration has no errors (nginx -t)" 'nginx -t'
check "port 80 with Host go.lab.internal answers from go-hello" \
  'via_nginx go.lab.internal / | grep -q "^Hello from go-hello"'
check "port 80 with Host py.lab.internal answers from py-hello" \
  'via_nginx py.lab.internal / | grep -q "^Hello from py-hello"'
check "go.lab.internal/health and py.lab.internal/health answer UP through nginx" \
  'via_nginx go.lab.internal /health | jq -e ".status == \"UP\"" \
    && via_nginx py.lab.internal /health | jq -e ".status == \"UP\""'
# Any answer is fine (the stock page, a 404, a closed connection), as long as no app gives it.
check "port 80 with any other name (Host: $OTHER_HOST) reaches neither app" \
  'systemctl is-active --quiet nginx \
    && ! curl -s -m 5 -H "Host: $OTHER_HOST" http://127.0.0.1/ | grep -qE "^Hello from (go|py)-hello"'

# Last, because they kill the apps (the trap restarts any that stay down).
restart_test go-hello 9001
restart_test py-hello 9002
trap - EXIT
restore_units
finish
