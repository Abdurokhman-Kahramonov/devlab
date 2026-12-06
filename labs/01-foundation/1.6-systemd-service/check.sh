#!/usr/bin/env bash
# Lab 1.6 check. Commands are single-quoted on purpose (they run later, in check()).
# shellcheck disable=SC2016
# shellcheck source=/dev/null
source /opt/devlab/lib/check.sh

check "/etc/systemd/system/shop.service exists" 'test -f /etc/systemd/system/shop.service'
check "shop.service is enabled (starts at boot)" 'systemctl is-enabled --quiet shop'
check "shop.service is active" 'systemctl is-active --quiet shop'
check "the app runs as the user shop" \
  'pid=$(systemctl show -p MainPID --value shop); test "$pid" -gt 0 && test "$(ps -o user= -p "$pid")" = shop'
retry "the app answers on :8080 (/actuator/health is UP)" 60 \
  'curl -fs localhost:8080/actuator/health | grep -q UP'
check "systemd restarts the app after kill -9" '
  old=$(systemctl show -p MainPID --value shop)
  test "$old" -gt 0 && curl -fs localhost:8080/actuator/health >/dev/null || exit 1
  kill -9 "$old"
  for _ in $(seq 120); do
    sleep 1
    new=$(systemctl show -p MainPID --value shop)
    if test "$new" -gt 0 && test "$new" != "$old" && curl -fs localhost:8080/actuator/health >/dev/null; then
      exit 0
    fi
  done
  exit 1'
finish
