#!/usr/bin/env bash
# Lab 1.7 check. Commands are single-quoted on purpose (they run later, in check()).
# shellcheck disable=SC2016
# shellcheck source=/dev/null
source /opt/devlab/lib/check.sh
# shellcheck source=/dev/null
source /opt/devlab/lib/shop.sh
export -f devlab_port_8080_is_service

check "shop.service is still enabled" 'test "$(systemctl is-enabled shop)" = enabled'
# A java started by hand could also answer on :8080, so the listener must belong to the service.
retry "shop.service answers on :8080 (/actuator/health is UP)" 60 \
  'curl -fs localhost:8080/actuator/health | grep -q UP && devlab_port_8080_is_service'
# A crash-looping service is "active" for a few seconds after every restart, so look twice.
check "shop.service stays up (same process, no restarts for 10 s)" '
  pid=$(systemctl show -p MainPID --value shop)
  restarts=$(systemctl show -p NRestarts --value shop)
  systemctl is-active --quiet shop && test "$pid" -gt 0 || exit 1
  sleep 10
  systemctl is-active --quiet shop \
    && test "$(systemctl show -p MainPID --value shop)" = "$pid" \
    && test "$(systemctl show -p NRestarts --value shop)" = "$restarts"'
check "it still runs /opt/shop/shop.jar" \
  'systemctl show -p ExecStart --value shop | grep -q "/opt/shop/shop.jar"'
check "shop.jar is the original one" \
  'sha256sum --quiet -c /var/lib/devlab/1.7-journalctl-fix/shop.sha256'
check "the app runs as the user shop" \
  'pid=$(systemctl show -p MainPID --value shop); test "$pid" -gt 0 && test "$(ps -o user= -p "$pid")" = shop'
finish
