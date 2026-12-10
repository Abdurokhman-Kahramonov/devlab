#!/usr/bin/env bash
# Lab 2.12 check on web1. It only reads: the shop's readiness, systemd's view of shop.service
# (main process, restart count) over 20 s, and the memory limit of its control group. Check can be
# clicked again.
# shellcheck source=/dev/null
source /opt/devlab/lib/check.sh

MIN=$((256 * 1024 * 1024))
ready() {
  curl -fs -m 5 http://localhost:8080/actuator/health/readiness 2>/dev/null |
    jq -e '.status == "UP"' >/dev/null 2>&1
}
prop() { systemctl show -p "$1" --value shop.service 2>/dev/null; }
# 0 when the shop's last run ended because the kernel killed it for its memory limit. systemd
# keeps that Result while it waits to start the shop again (auto-restart).
oom_killed() { [ "$(prop Result)" = oom-kill ]; }
SINCE=$(date +%s)
OOM=0

# --- ready ---------------------------------------------------------------------------------------
# A shop that was just restarted needs 20-40 s. Wait up to 150 s while it is starting, and also
# while systemd waits to start it again: a shop that couldn't reach its database (fixed last,
# a moment ago) comes back by itself 10 s later. Stop waiting when it is stopped or failed, or
# when it was killed for its memory limit (a shop that runs out of memory in a loop won't get
# ready by waiting).
DEADLINE=$((SECONDS + 150))
READY=0
while true; do
  if ready; then
    READY=1
    break
  fi
  STATE=$(systemctl is-active shop.service 2>/dev/null)
  case "$STATE" in active | activating | reloading) ;; *) break ;; esac
  if [ "$(prop SubState)" = auto-restart ] && oom_killed; then
    OOM=1
    break
  fi
  [ "$SECONDS" -lt "$DEADLINE" ] || break
  sleep 2
done
check "the shop on web1 runs and is ready (/actuator/health/readiness says UP: it reaches its database)" \
  "[ $READY = 1 ]"
if [ "$READY" = 0 ]; then
  info "shop.service is $(systemctl is-active shop.service 2>/dev/null) ($(prop SubState)); systemd started it again $(prop NRestarts) time(s) since it was last started (systemctl status shop, journalctl -u shop)"
fi

# --- stays up ------------------------------------------------------------------------------------
STABLE=0
if [ "$READY" = 1 ]; then
  PID=$(prop MainPID)
  RESTARTS=$(prop NRestarts)
  STABLE=1
  for _ in 1 2 3 4; do
    sleep 5
    if [ "$(prop MainPID)" != "$PID" ] || [ "$(prop NRestarts)" != "$RESTARTS" ] || ! ready; then
      STABLE=0
      break
    fi
  done
  check "the shop keeps running for 20 s: same process, no restart, still ready" "[ $STABLE = 1 ]"
  [ "$STABLE" = 1 ] || info "within 20 s the shop was restarted or stopped answering (journalctl -u shop -n 30)"
else
  check "the shop keeps running for 20 s: same process, no restart, still ready (not checked: it isn't ready)" 'false'
fi

# --- memory --------------------------------------------------------------------------------------
# The limit the running service really has (its control group), else systemd's setting.
LIMIT=$(cat /sys/fs/cgroup/system.slice/shop.service/memory.max 2>/dev/null)
[ -n "$LIMIT" ] || LIMIT=$(prop MemoryMax)
ENOUGH=0
case "$LIMIT" in
  max | infinity) ENOUGH=1 ;;
  *) [[ $LIMIT =~ ^[0-9]+$ ]] && [ "$LIMIT" -ge "$MIN" ] && ENOUGH=1 ;;
esac
check "shop.service's memory limit is not below 256 MB (or there is none)" "[ $ENOUGH = 1 ]"
SET=$(prop MemoryMax)
if [ "$SET" != "$LIMIT" ] && { [ "$SET" != infinity ] || [ "$LIMIT" != max ]; }; then
  info "systemd's setting for shop.service ($SET) is not what the running service has ($LIMIT): restart it (after systemctl daemon-reload)"
fi
# Killed for its memory during this check? (The limit line alone can pass with a limit the shop
# doesn't fit in.)
if [ "$OOM" = 0 ] && { [ "$READY" = 0 ] || [ "$STABLE" = 0 ]; }; then
  if oom_killed || journalctl -u shop.service --since "@$SINCE" -o cat 2>/dev/null | grep -q "Failed with result 'oom-kill'"; then
    OOM=1
  fi
fi
if [ "$OOM" = 1 ]; then
  if [[ $LIMIT =~ ^[0-9]+$ ]]; then
    info "the kernel killed the shop because it went over its memory limit ($((LIMIT / 1024 / 1024)) MB): the shop needs more than that"
  else
    info "the kernel killed the shop because it went over its memory limit"
  fi
fi
finish
