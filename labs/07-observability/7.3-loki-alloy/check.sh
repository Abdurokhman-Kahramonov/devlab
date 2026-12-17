#!/usr/bin/env bash
# Lab 7.3 check. Commands are single-quoted on purpose (they run later, in check()).
# The check sends requests of its own and looks for them in Loki, before and after a restart of Alloy.
# shellcheck disable=SC2016
# shellcheck source=/dev/null
source /opt/devlab/lib/check.sh
# shellcheck source=/dev/null
source /opt/devlab/lib/mon.sh
LOKI=$DEVLAB_LOKI_URL/loki/api/v1
ERRORS=/home/learner/answers/errors.logql
export LOKI ERRORS

# loki <query>: the log lines of the last hour that fit, one per line.
loki() {
  curl -sG -m 20 "$LOKI/query_range" --data-urlencode "query=$1" --data-urlencode "since=1h" --data-urlencode "limit=1000" |
    jq -r '.data.result[]?.values[][1]'
}
# request: sends one through nginx and prints its id.
request() {
  curl -s -m 10 -o /dev/null -D - localhost/api/products/2 | tr -d '\r' | sed -n 's/^x-request-id: //Ip'
}
# once <app> <id>: exactly one line of this app has the id.
once() { test -n "$2" && test "$(loki "{app=\"$1\"} |= \"$2\"" | wc -l)" = 1; }
export -f loki once

# Right after a start of the VM, both need a moment.
devlab_wait_shop 60 >/dev/null 2>&1
retry "Loki answers" 40 'curl -fs -m 10 "$DEVLAB_LOKI_URL/ready"'
# "static" and "transient" also exit 0 for is-enabled, but never start at boot.
check "Alloy runs, and starts at boot" 'systemctl is-active alloy && test "$(systemctl is-enabled alloy)" = enabled'

# Only streams with lines from now on count: those of an earlier try stay in Loki.
START=$(($(date +%s) - 2))
ID=$(request)
export ID
retry "the check's request is in Loki: {app=\"shop\"}" 30 'once shop "$ID"'
# Nothing has come from the shop for half a minute: no need to wait as long for the rest.
WAIT=30
if ! once shop "$ID"; then WAIT=2; fi
retry "the same id from nginx: {app=\"nginx\"}" "$WAIT" 'once nginx "$ID"'
# Customers with the old link cause a warning every few seconds.
retry "the level is a label: {app=\"shop\", level=\"WARN\"}" "$((WAIT / 2))" '
  loki "{app=\"shop\", level=\"WARN\"}" | jq -es "length > 0 and all(.[]; .log.level == \"WARN\")"'
check "the lines are as the shop wrote them: {app=\"shop\"} | json | path=\"/api/products/2\"" \
  'loki "{app=\"shop\"} | json | path=\"/api/products/2\" |= \"$ID\"" | grep -q .'

# The streams, without the tutorial's.
SERIES=$(curl -sG -m 20 "$LOKI/series" --data-urlencode "start=$START" 2>/dev/null | jq -c '.data |= map(select(.app != "tea"))')
export SERIES
check "no label has values that never end (request id, path, time, duration)" '
  jq -e "(.data | length) > 0 and (.data | length) <= 25 and all(.data[]; (keys
    | map(ascii_downcase | gsub(\"[^a-z]\"; \"\")) | any(.[]; . == \"requestid\" or . == \"id\" or . == \"path\" or . == \"time\" or . == \"timestamp\" or . == \"durationms\" or . == \"duration\" or . == \"ms\" or . == \"latency\" or . == \"seconds\")) | not)
    and all(.data[]; del(.filename) | all(.[]; startswith(\"/\") | not))" <<<"$SERIES"'
# A restart: goes on where it was.
systemctl try-restart alloy
# A line of another program: it is older than the next request, so it would be there by then.
OTHER="devlab-check-$RANDOM$RANDOM"
logger -t devlab-check "$OTHER is not for Loki"
NEXT=$(request)
export NEXT OTHER
retry "after a restart of Alloy, new lines still arrive" "$WAIT" 'once shop "$NEXT" && once nginx "$NEXT"'
check "and no line is there twice" 'once shop "$ID" && once nginx "$ID"'

check "only the shop's part of the journal is in Loki, and no other labels for app" '
  once shop "$NEXT" && test -z "$(loki "{service_name=~\".+\"} |= \"$OTHER\"")" &&
  jq -e "(.data | length) > 0 and all(.data[]; .app == \"shop\" or .app == \"nginx\")" <<<"$SERIES"'

check "missing.txt: the product that is gone" \
  'test "$(tr -cd 0-9 </home/learner/answers/missing.txt)" = "$(cat /var/lib/devlab/7.3-loki-alloy/missing)"'
# at <query>: its answer at the moment NOW, as "<path> <number>" lines.
at() {
  curl -sG -m 20 "$LOKI/query" --data-urlencode "query=$1" --data-urlencode "time=$NOW" |
    jq -r '.data | select(.resultType == "vector") | .result[] | "\(.metric.path // "-") \(.value[1])"' | sort
}
NOW=$(($(date +%s) - 5))
export NOW
export -f at
if [ ! -s "$ERRORS" ]; then
  info "There is no query in ~/answers/errors.logql yet."
else
  SAYS=$(curl -sG -m 20 "$LOKI/query" --data-urlencode "query=$(cat "$ERRORS")" --data-urlencode "time=$NOW" | head -c 300)
  if [[ "$SAYS" != '{"status":"success"'* ]]; then info "Loki doesn't accept your query: $(tr -d '[:cntrl:]' <<<"$SAYS")"; fi
fi
check "errors.logql: counts the failed requests per path" '
  want=$(at "sum by (path) (count_over_time({app=\"shop\"} | json | __error__=\"\" | status >= 400 [5m]))")
  test -n "$want" && test "$(at "$(cat "$ERRORS")")" = "$want"'
finish
