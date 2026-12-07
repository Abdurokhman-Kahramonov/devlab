#!/usr/bin/env bash
# Lab 2.2 check. Commands are single-quoted on purpose (they run later, in check()).
# shellcheck disable=SC2016
# shellcheck source=/dev/null
source /opt/devlab/lib/check.sh
# shellcheck source=/dev/null
source /opt/devlab/lib/shop.sh
export -f devlab_port_8080_is_service

# web1's address on the lab network, the one other machines use (not 127.0.0.1).
WEB1_IP=$(ip -4 -o addr show scope global | awk '{print $4}' | cut -d/ -f1 | head -n 1)
export WEB1_IP

# True when the effective nginx config (every file it reads, comments removed) sets header $1 for
# the upstream with proxy_set_header.
header_set() {
  nginx -T 2>/dev/null | sed 's/#.*//' \
    | grep -Eiq "(^|[;{[:space:]])proxy_set_header[[:space:]]+$1[[:space:]]+[^[:space:];]"
}
export -f header_set

# After a change the shop needs 20-30 s to start again, so wait for it first. A java started by
# hand could also answer on :8080, so the listener must belong to the service.
retry "shop.service answers on 127.0.0.1:8080" 90 \
  'curl -fs -m 5 http://127.0.0.1:8080/actuator/health | grep -q UP && devlab_port_8080_is_service'
retry "port 80 (nginx) returns the shop's products at /api/products" 10 \
  'curl -fs -m 10 http://localhost/api/products | jq -e "any(.[]; .name == \"Coffee mug\")"'
check "port 8080 does not answer on web1's own address ($WEB1_IP), only on 127.0.0.1" \
  'test -n "$WEB1_IP" && curl -fs -m 5 http://127.0.0.1:8080/actuator/health >/dev/null \
    && ! curl -s -m 5 -o /dev/null "http://$WEB1_IP:8080/"'
check "nginx passes the Host header to the shop" 'header_set Host'
check "nginx passes the X-Real-IP header to the shop" 'header_set X-Real-IP'
check "nginx passes the X-Forwarded-For header to the shop" 'header_set X-Forwarded-For'
check "nginx passes the X-Forwarded-Proto header to the shop" 'header_set X-Forwarded-Proto'

# Last, because it stops the shop: with the app down, nginx must show the maintenance page with an
# error status. restore_shop starts shop.service again if it was running (or starting), so the
# learner's shop keeps working and Check can be clicked again; the trap covers an early exit.
SHOP_WAS=$(systemctl is-active shop || true)
restore_shop() {
  case "$SHOP_WAS" in
    active | activating | reloading) ;;
    *) return 0 ;;
  esac
  systemctl start shop
  if devlab_wait_shop 120; then
    info "shop.service was stopped for the maintenance-page test and is running again"
  else
    info "shop.service was started again after the maintenance-page test but isn't answering yet"
  fi
}
trap restore_shop EXIT
systemctl stop shop
check "with the shop stopped, port 80 shows the maintenance page (status 502, 503 or 504)" '
  code=$(curl -s -m 10 -o /dev/null -w "%{http_code}" http://localhost/api/products)
  case "$code" in 502|503|504) ;; *) exit 1 ;; esac
  curl -s -m 10 http://localhost/api/products | grep -q "Back in a few minutes"'
trap - EXIT
restore_shop
finish
