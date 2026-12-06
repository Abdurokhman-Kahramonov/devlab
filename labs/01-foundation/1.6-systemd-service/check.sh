#!/usr/bin/env bash
# Lab 1.6 check. Commands are single-quoted on purpose (they run later, in check()).
# shellcheck disable=SC2016
# shellcheck source=/dev/null
source /opt/devlab/lib/check.sh
# shellcheck source=/dev/null
source /opt/devlab/lib/shop.sh
export -f devlab_port_8080_is_service

check "/etc/systemd/system/shop.service exists" 'test -f /etc/systemd/system/shop.service'
# "static" (no [Install] section) also exits 0 for is-enabled, but never starts at boot.
check "shop.service is enabled (starts at boot)" 'test "$(systemctl is-enabled shop)" = enabled'
check "shop.service is active" 'systemctl is-active --quiet shop'
check "the app runs as the user shop" \
  'pid=$(systemctl show -p MainPID --value shop); test "$pid" -gt 0 && test "$(ps -o user= -p "$pid")" = shop'
# A java started by hand could also answer on :8080, so the listener must belong to the service.
retry "shop.service answers on :8080 (/actuator/health is UP)" 60 \
  'curl -fs localhost:8080/actuator/health | grep -q UP && devlab_port_8080_is_service'
check "systemd restarts the app after kill -9" '
  old=$(systemctl show -p MainPID --value shop)
  test "$old" -gt 0 && devlab_port_8080_is_service || exit 1
  kill -9 "$old"
  for _ in $(seq 120); do
    sleep 1
    new=$(systemctl show -p MainPID --value shop)
    if test "$new" -gt 0 && test "$new" != "$old" \
      && curl -fs localhost:8080/actuator/health >/dev/null && devlab_port_8080_is_service; then
      exit 0
    fi
  done
  exit 1'
finish
