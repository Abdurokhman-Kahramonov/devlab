#!/usr/bin/env bash
# Lab 7.6 check. Commands are single-quoted on purpose (they run later, in check()).
# Three parts: the rules that Prometheus has loaded, tried with made-up numbers (promtool test rules);
# Alertmanager, tried with made-up alerts; and real errors in shop, from start to "resolved".
# shellcheck disable=SC2016
# shellcheck source=/dev/null
source /opt/devlab/lib/check.sh
# shellcheck source=/dev/null
source /opt/devlab/lib/mon.sh
DIR=$(mktemp -d)
MESSAGES=/var/lib/pager/messages
export DIR MESSAGES

finish_check() {
  devlab_mon_chaos_off 2>/dev/null
  systemctl stop devlab-chaos-off.timer 2>/dev/null
  rm -rf "${DIR:?}"
}
trap finish_check EXIT
devlab_mon_chaos_off 2>/dev/null

retry "Prometheus, Alertmanager and the pager run, and shop is watched" 20 '
  systemctl is-active prometheus alertmanager pager &&
  curl -sG -m 5 "$DEVLAB_PROMETHEUS_URL/api/v1/query" --data-urlencode "query=up{job=\"shop\"}" |
    jq -e ".data.result[0].value[1] == \"1\""'

# --- the rules --------------------------------------------------------------------------------
# What Prometheus really uses, not what a file says. JSON is YAML too, so promtool reads it.
curl -s -m 10 "$DEVLAB_PROMETHEUS_URL/api/v1/rules" | jq '{groups: [.data.groups[] | {name: (.file + .name), rules: [.rules[] |
  if .type == "alerting" then {alert: .name, expr: .query, for: "\(.duration)s", keep_firing_for: "\(.keepFiringFor // 0)s",
    labels: (.labels // {})}
  else {record: .name, expr: .query, labels: (.labels // {})} end]}]}' >"$DIR/rules.yml" 2>/dev/null
# rule <alert> <jq condition>: for the only rule with this name.
rule() {
  jq -e --arg a "$1" "[.groups[].rules[] | select(.alert == \$a)] | length == 1 and (.[0] | $2)" "$DIR/rules.yml"
}
export -f rule
check "Prometheus has loaded the rule ShopDown: 15 seconds, severity page" \
  'rule ShopDown ".for == \"15s\" and .labels.severity == \"page\""'
check "Prometheus has loaded the rule ShopErrors: 15 seconds, severity page" \
  'rule ShopErrors ".for == \"15s\" and .labels.severity == \"page\""'
check "Prometheus has loaded the rule DiskAlmostFull: 15 seconds, severity ticket" \
  'rule DiskAlmostFull ".for == \"15s\" and .labels.severity == \"ticket\""'
check "Prometheus sends alerts to Alertmanager" '
  curl -s -m 5 "$DEVLAB_PROMETHEUS_URL/api/v1/alertmanagers" | jq -e ".data.activeAlertmanagers | length > 0"'

# labels <query>: the labels of the first result in the running Prometheus, as {a="b",...}.
labels() {
  curl -sG -m 10 "$DEVLAB_PROMETHEUS_URL/api/v1/query" --data-urlencode "query=$1" |
    jq -r '.data.result[0].metric // {} | del(.__name__) | to_entries | map("\(.key)=\(.value | tojson)") | "{\(join(","))}"'
}
SHOP=$(labels 'up{job="shop"}') NODE=$(labels 'up{job="node"}')
DISK=$(labels 'node_filesystem_avail_bytes{mountpoint="/"}')
# Requests to the shop's API: answered, failed (5xx, SERVER_ERROR) and not found (404, CLIENT_ERROR).
# Rules that count by status, by outcome or only /api all see the same.
OK_SERIES=$(labels 'http_server_requests_seconds_count{job="shop",status="200",uri=~"/api.*"}')
if [ "$OK_SERIES" = "{}" ]; then OK_SERIES=$(labels 'http_server_requests_seconds_count{job="shop",status="200"}'); fi
BAD_SERIES=${OK_SERIES//'status="200"'/'status="500"'} BAD_SERIES=${BAD_SERIES//'outcome="SUCCESS"'/'outcome="SERVER_ERROR"'}
LOST_SERIES=${OK_SERIES//'status="200"'/'status="404"'} LOST_SERIES=${LOST_SERIES//'outcome="SUCCESS"'/'outcome="CLIENT_ERROR"'}
# Another file system, nearly full: only / counts.
BOOT=${DISK//'mountpoint="/"'/'mountpoint="/boot"'}
export SHOP NODE DISK BOOT OK_SERIES BAD_SERIES LOST_SERIES

# made_up <alert> <second>:<0|1>[,...] <series> <values> [...]: with these numbers (one every 5 s),
# does the alert fire (1) or not (0) at that time?
made_up() {
  local alert=$1 when=$2 file
  shift 2
  file=$(mktemp "$DIR/test-XXXXXX.yml") || return 1
  jq -n --arg alert "$alert" --arg when "$when" '$ARGS.positional as $s | {
      rule_files: ["rules.yml"], evaluation_interval: "5s",
      tests: [{interval: "5s",
        input_series: [range(0; $s | length; 2) | {series: $s[.], values: $s[. + 1]}],
        promql_expr_test: [$when | split(",")[] | split(":") | {
          expr: "count(ALERTS{alertname=\"\($alert)\",alertstate=\"firing\"}) > bool 0", eval_time: "\(.[0])s",
          exp_samples: (if .[1] == "1" then [{labels: "{}", value: 1}] else [] end)}]}]}' \
    --args "$@" >"$file" && promtool test rules "$file"
}
export -f made_up
check "made-up numbers: shop is away for 10 seconds, and nobody is woken" \
  'rule ShopDown true && made_up ShopDown 30:0,35:0,40:0,50:0,70:0 "up$SHOP" "1x5 0 0 1x20"'
check "made-up numbers: shop is down, and ShopDown fires after 15 seconds" \
  'made_up ShopDown 25:0,40:0,55:1,100:1 "up$SHOP" "1x5 0x20" "up$NODE" "1x40"'
check "made-up numbers: only the server's own numbers are missing, and ShopDown is silent" \
  'rule ShopDown true && made_up ShopDown 60:0,100:0 "up$SHOP" "1x40" "up$NODE" "1x5 0x20"'
check "made-up numbers: 8 % errors (and 20 % not found) are no alarm, 12 % errors are" '
  rule ShopErrors true &&
  made_up ShopErrors 60:0,100:0 "http_server_requests_seconds_count$OK_SERIES" "0+72x40" "http_server_requests_seconds_count$BAD_SERIES" "0+8x40" \
    "http_server_requests_seconds_count$LOST_SERIES" "0+20x40" "up$SHOP" "1x40" &&
  made_up ShopErrors 100:1 "http_server_requests_seconds_count$OK_SERIES" "0+88x40" "http_server_requests_seconds_count$BAD_SERIES" "0+12x40" "up$SHOP" "1x40"'
check "made-up numbers: 12 % of the disk available is no alarm, 8 % is" '
  rule DiskAlmostFull true &&
  made_up DiskAlmostFull 60:0,100:0 "node_filesystem_avail_bytes$DISK" "12x40" "node_filesystem_free_bytes$DISK" "13x40" "node_filesystem_size_bytes$DISK" "100x40" \
    "node_filesystem_avail_bytes$BOOT" "5x40" "node_filesystem_free_bytes$BOOT" "5x40" "node_filesystem_size_bytes$BOOT" "100x40" &&
  made_up DiskAlmostFull 60:1 "node_filesystem_avail_bytes$DISK" "8x40" "node_filesystem_free_bytes$DISK" "13x40" "node_filesystem_size_bytes$DISK" "100x40"'

# --- Alertmanager -----------------------------------------------------------------------------
# Three alerts at once: two for the phone, one ticket. They end by themselves.
RUN=check-$RANDOM$RANDOM
export RUN
SINCE=$(date +%s.%N)
export SINCE
jq -n --arg run "$RUN" --arg end "$(date -u -d '+40 seconds' +%FT%TZ)" '
  [["CheckA", "page", "shop"], ["CheckB", "page", "node"], ["CheckC", "ticket", "node"]] | map({
    labels: {alertname: .[0], severity: .[1], job: .[2], instance: "\($run)-\(.[0])", devlab_check: $run},
    annotations: {summary: "a test of the check, no real alert"}, endsAt: $end})' |
  curl -s -m 10 -o /dev/null -H 'Content-Type: application/json' -d @- http://127.0.0.1:19093/api/v2/alerts
# Errors in shop start now too, so that the check doesn't wait twice.
BAD_SINCE=$(date +%s.%N)
export BAD_SINCE
devlab_mon_chaos 'errors?percent=50' ||
  info "The check couldn't make errors in the shop. That isn't your mistake: run the check again."

# messages <jq condition>: is there a message since the start of this check that fits?
messages() { jq -se --argjson since "$SINCE" "any(.[]; .at > \$since and ($1))" "$MESSAGES"; }
export -f messages
retry "two alerts of severity page arrive together, in one message to /page" 25 '
  messages ".path == \"/page\" and ([.alerts[] | select(.labels.devlab_check == \"$RUN\") | .name] | unique == [\"CheckA\", \"CheckB\"])"'
retry "an alert of severity ticket goes to /ticket" 10 '
  messages ".path == \"/ticket\" and any(.alerts[]; .labels.devlab_check == \"$RUN\" and .name == \"CheckC\")"'
check "and doesn't ring the phone" '
  messages ".path == \"/ticket\"" && ! messages ".path == \"/page\" and any(.alerts[]; .name == \"CheckC\")"'

# --- from start to end ------------------------------------------------------------------------
if rule ShopErrors true &>/dev/null; then WAIT=60; else WAIT=1; fi
retry "real errors in shop: ShopErrors arrives on /page within a minute" "$WAIT" '
  messages ".path == \"/page\" and any(.alerts[]; .name == \"ShopErrors\" and .status == \"firing\")"'
devlab_mon_chaos_off
OVER=$(date +%s.%N)
export OVER
if [ "$WAIT" = 60 ]; then WAIT=90; fi
retry "the errors are over: a message says resolved" "$WAIT" '
  messages ".at > $OVER and .path == \"/page\" and any(.alerts[]; .name == \"ShopErrors\" and .status == \"resolved\")"'
finish
