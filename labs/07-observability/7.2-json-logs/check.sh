#!/usr/bin/env bash
# Lab 7.2 check. Commands are single-quoted on purpose (they run later, in check()).
# The check sends a request of its own and follows it; the learner's numbers are counted again.
# shellcheck disable=SC2016
# shellcheck source=/dev/null
source /opt/devlab/lib/check.sh
# shellcheck source=/dev/null
source /opt/devlab/lib/mon.sh

PRODUCT=$(cat /var/lib/devlab/7.2-json-logs/product)
ORDER=/home/learner/answers/order.txt ERRORS=/home/learner/answers/errors.txt
LINES=$(mktemp -d)
trap 'rm -rf "${LINES:?}"' EXIT
export PRODUCT ORDER ERRORS LINES
export -f devlab_port_8080_is_service

check "the shop runs as shop.service and answers through nginx" \
  'devlab_port_8080_is_service && curl -fs -m 10 -o /dev/null localhost/api/products'

ID=$(curl -s -m 10 -o /dev/null -D - "localhost/api/products/1?check=$RANDOM" | tr -d '\r' | sed -n 's/^x-request-id: //Ip')
export ID
sleep 2
# What the shop itself wrote since its last start, without systemd's own lines.
journalctl _SYSTEMD_INVOCATION_ID="$(systemctl show -p InvocationID --value shop)" _TRANSPORT=stdout -o cat --no-pager >"$LINES/now" 2>/dev/null
# All JSON lines of the shop, also from before a restart.
journalctl -u shop -o cat --no-pager 2>/dev/null | grep '^{' | jq -cR 'fromjson?' >"$LINES/json"

check "every line that the shop writes is JSON" \
  'test -s "$LINES/now" && ! grep -qv "^{" "$LINES/now" && jq -e . "$LINES/now"'
check "the shop logs a line for every request: the check'\''s own one is there, with its id" '
  test -n "$ID" && jq -es --arg id "$ID" "any(.[]; .requestId == \$id and .path == \"/api/products/1\" and .status == 200)" "$LINES/json"'
check "the same id is in nginx'\''s log" \
  'test -n "$ID" && grep -F "\"requestId\":\"$ID\"" /var/log/nginx/shop.log | jq -e "select(.status == 200)"'

# value <name>: from order.txt
value() { tr -d " \t\r\"'" <"$ORDER" | sed -n "s/^$1=//p" | tail -n 1; }
export -f value
if [ ! -f "$ORDER" ]; then info "There is no ~/answers/order.txt yet (two lines: id=… and product=…)."; fi
check "order.txt: the id belongs to a failed order of that customer" '
  id=$(value id) && test -n "$id" &&
  jq -es --arg id "$id" --arg p "$PRODUCT" "map(select(.requestId == \$id))
    | any(.[]; .path == \"/api/orders\" and .status == 400) and any(.[]; .message | endswith(\"product with id \" + \$p))" "$LINES/json"'
check "order.txt: the product number that is wrong" 'test "$(value product)" = "$PRODUCT"'

# The learner's minute, counted again. Only a full minute after the change counts: one with a request
# line before it and one after it.
MINUTE=$(tr -d " \t\r\"'" <"$ERRORS" 2>/dev/null | sed -n 's/^minute=//p' | cut -c1-16)
export MINUTE
if [ ! -f "$ERRORS" ]; then
  info "There is no ~/answers/errors.txt yet (minute=…, then lines with a number and a path)."
fi
full_minute() {
  [[ $MINUTE =~ ^[0-9]{4}-[0-9]{2}-[0-9]{2}T[0-9]{2}:[0-9]{2}$ ]] &&
    jq -es --arg m "$MINUTE" 'map(select(.status) | .["@timestamp"][:16]) | (min < $m) and (max > $m) and any(.[]; . == $m)' "$LINES/json"
}
counted() {
  jq -r --arg m "$MINUTE" 'select(.status and .status >= 400 and (.["@timestamp"] | startswith($m))) | .path' "$LINES/json" |
    sort | uniq -c | awk '{print $1, $2}'
}
given() { tr -d '\r' <"$ERRORS" | grep -E '^[[:space:]]*[0-9]+[[:space:]]+/' | awk '{print $1, $2}' | sort -k2; }
export -f full_minute counted given
check "errors.txt: a full minute after the change (as in @timestamp)" 'full_minute'
check "errors.txt: the right number for each path" \
  'full_minute && test -n "$(given)" && test "$(given)" = "$(counted | sort -k2)"'

check "the customers are still there" 'systemctl is-active customers'
finish
