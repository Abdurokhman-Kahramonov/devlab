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

# --- ready ---------------------------------------------------------------------------------------
# A shop that was just restarted needs 20-40 s. Wait up to 150 s while it is starting, but stop
# waiting when it is stopped or failed, or when systemd had to start it again meanwhile (a shop
# that crashes in a loop won't get ready by waiting).
DEADLINE=$((SECONDS + 150))
START_RESTARTS=$(prop NRestarts)
READY=0
while true; do
  if ready; then
    READY=1
    break
  fi
  STATE=$(systemctl is-active shop.service 2>/dev/null)
  case "$STATE" in active | activating | reloading) ;; *) break ;; esac
  [ "$(prop NRestarts)" = "$START_RESTARTS" ] || break
  [ "$SECONDS" -lt "$DEADLINE" ] || break
  sleep 2
done
check "the shop on web1 runs and is ready (/actuator/health/readiness says UP: it reaches its database)" \
  "[ $READY = 1 ]"
if [ "$READY" = 0 ]; then
  info "shop.service is $(systemctl is-active shop.service 2>/dev/null); systemd started it again $(prop NRestarts) time(s) since it was last started (systemctl status shop, journalctl -u shop)"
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
check "shop.service may use at least 256 MB of memory (or has no limit)" "[ $ENOUGH = 1 ]"
SET=$(prop MemoryMax)
if [ "$SET" != "$LIMIT" ] && { [ "$SET" != infinity ] || [ "$LIMIT" != max ]; }; then
  info "systemd's setting for shop.service ($SET) is not what the running service has ($LIMIT): restart it (after systemctl daemon-reload)"
fi
finish
