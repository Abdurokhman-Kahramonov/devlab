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

# The Host name the check asks port 80 for; nginx must pass it on to the shop ($host and
# $http_host both give exactly this; without a Host line nginx would send "127.0.0.1:8080").
VISITOR_HOST=shop.lab.internal
# What nginx really sent to the shop for one request (see capture_proxied_request).
WORK=$(mktemp -d)
REQUEST=$WORK/request.txt
export REQUEST
TCPDUMP_PID=
SHOP_WAS=
SHOP_STOPPED=0

# Starts shop.service again if the check stopped it and it was running (or starting) before.
restore_shop() {
  [ "$SHOP_STOPPED" = 1 ] || return 0
  SHOP_STOPPED=0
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

# Leaves nothing behind: no tcpdump, no temp files, the shop running as before.
cleanup() {
  if [ -n "$TCPDUMP_PID" ]; then
    kill "$TCPDUMP_PID" 2>/dev/null || true
    wait "$TCPDUMP_PID" 2>/dev/null || true
    TCPDUMP_PID=
  fi
  rm -rf "$WORK"
  restore_shop
}
trap cleanup EXIT

# Sends one request to port 80 and records the request nginx passes to the shop on 127.0.0.1:8080:
# the first TCP segment whose data starts with "GET " (0x47455420). Reading what nginx sends,
# instead of its config files, accepts every valid style (four lines, `include proxy_params`,
# http/server/location level) and catches configs that weren't reloaded or that a
# location-level proxy_set_header silently replaces.
capture_proxied_request() {
  local err=$WORK/tcpdump.err
  : >"$REQUEST"
  timeout 10 tcpdump -i lo -n -A -l -c 1 \
    'tcp dst port 8080 and tcp[((tcp[12]&0xf0)>>2):4] = 0x47455420' >"$REQUEST" 2>"$err" &
  TCPDUMP_PID=$!
  # tcpdump prints "listening on lo" once it captures; don't send the request before that.
  for _ in $(seq 50); do
    grep -q 'listening on' "$err" && break
    sleep 0.1
  done
  curl -s -m 5 -o /dev/null -H "Host: $VISITOR_HOST" http://127.0.0.1/api/products || true
  wait "$TCPDUMP_PID" 2>/dev/null || true
  TCPDUMP_PID=
}

# After a change the shop needs 20-30 s to start again, so wait for it first. A java started by
# hand could also answer on :8080, so the listener must belong to the service.
retry "shop.service answers on 127.0.0.1:8080" 90 \
  'curl -fs -m 5 http://127.0.0.1:8080/actuator/health | grep -q UP && devlab_port_8080_is_service'
retry "port 80 (nginx) returns the shop's products at /api/products" 10 \
  'curl -fs -m 10 http://localhost/api/products | jq -e "any(.[]; .name == \"Coffee mug\")"'
if [ -n "$WEB1_IP" ]; then
  check "port 8080 does not answer on web1's own address ($WEB1_IP), only on 127.0.0.1" \
    'curl -fs -m 5 http://127.0.0.1:8080/actuator/health >/dev/null \
      && ! curl -s -m 5 -o /dev/null "http://$WEB1_IP:8080/"'
else
  check "port 8080 does not answer on web1's own address (devlab could not find web1's address)" \
    'false'
fi
check "the nginx configuration has no errors (nginx -t)" 'nginx -t'

capture_proxied_request
if ! grep -aq 'GET ' "$REQUEST"; then
  info "devlab saw no request from nginx to the shop on 127.0.0.1:8080 (is port 80 proxied there?)"
fi
check "nginx passes the visitor's Host header to the shop (Host: $VISITOR_HOST)" \
  'grep -aiqE "^Host: shop\.lab\.internal(:80)?$" "$REQUEST"'
check "nginx passes X-Real-IP with the visitor's address to the shop" \
  'grep -aiqE "^X-Real-IP: 127\.0\.0\.1$" "$REQUEST"'
check "nginx passes X-Forwarded-For with the visitor's address to the shop" \
  'grep -aiqE "^X-Forwarded-For: (.*, *)?127\.0\.0\.1$" "$REQUEST"'
check "nginx passes X-Forwarded-Proto (http) to the shop" \
  'grep -aiqE "^X-Forwarded-Proto: http$" "$REQUEST"'

# Last, because it stops the shop: with the app down, nginx must show the maintenance page with an
# error status. cleanup (also the EXIT trap) starts shop.service again, so the learner's shop keeps
# working and Check can be clicked again.
SHOP_WAS=$(systemctl is-active shop || true)
SHOP_STOPPED=1
systemctl stop shop
check "with the shop stopped, port 80 shows the maintenance page (status 502, 503 or 504)" '
  code=$(curl -s -m 10 -o /dev/null -w "%{http_code}" http://localhost/api/products)
  case "$code" in 502|503|504) ;; *) exit 1 ;; esac
  curl -s -m 10 http://localhost/api/products | grep -q "Back in a few minutes"'
trap - EXIT
cleanup
finish
