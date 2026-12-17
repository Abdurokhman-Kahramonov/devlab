#!/usr/bin/env bash
# Lab 7.4 check. Commands are single-quoted on purpose (they run later, in check()).
# The learner's queries are compared with the check's own, at the same moment.
# The queries in variables are PromQL: their quotes are meant literally (SC2089, SC2090).
# shellcheck disable=SC2016,SC2089,SC2090
# shellcheck source=/dev/null
source /opt/devlab/lib/check.sh
# shellcheck source=/dev/null
source /opt/devlab/lib/mon.sh
API=$DEVLAB_PROMETHEUS_URL/api/v1
ANSWERS=/home/learner/answers
export API ANSWERS
# A check that was killed while node_exporter was stopped (see the end).
STOPPED=/run/devlab-7.4-stopped
if [ -e "$STOPPED" ]; then
  systemctl start node_exporter
  rm -f "$STOPPED"
fi

# "static" (no [Install] section) and "transient" (systemd-run) also exit 0 for is-enabled, but never start at boot.
check "node_exporter runs as a service, and starts at boot" \
  'systemctl is-active node_exporter && test "$(systemctl is-enabled node_exporter)" = enabled'
check "it has its own user: node_exporter, a system user" '
  pid=$(systemctl show -p MainPID --value node_exporter) && test "$pid" -gt 0 &&
  test "$(ps -o user:32= -p "$pid" | tr -d " ")" = node_exporter && test "$(id -u node_exporter)" -lt 1000'
check "it listens on 127.0.0.1:9100 only" \
  'test "$(ss -ltnH "sport = :9100" | awk "{print \$4}" | sort -u)" = "127.0.0.1:9100"'

# target <job> <field>: of the only target of this job.
target() {
  curl -s -m 10 "$API/targets?state=active" |
    jq -er --arg j "$1" "[.data.activeTargets[] | select(.labels.job == \$j)] | select(length == 1) | .[0].$2"
}
up() { test "$(target "$1" health)" = up; }
export -f target up
check "the configuration is valid" 'promtool check config /etc/prometheus/prometheus.yml'
retry "Prometheus fetches the server: job node is up" 20 'up node'
retry "Prometheus fetches the shop: job shop is up" 20 'up shop'
check "both every 5 seconds" \
  'test "$(target node scrapeInterval)" = 5s && test "$(target shop scrapeInterval)" = 5s'

# ask <query>: its result at the moment NOW, as "<status label> <value>" lines.
ask() {
  curl -sG -m 10 "$API/query" --data-urlencode "query=$1" --data-urlencode "time=$NOW" |
    jq -r '.data | if .resultType == "scalar" then "- \(.result[1])"
      elif .resultType == "vector" then .result[] | "\(.metric.status // "-") \(.value[1])" else empty end' | sort
}
# same <file> <query> <most lines>: the learner's query gives the same numbers, within 1 %.
same() {
  local mine theirs
  test -s "$ANSWERS/$1" || return 1
  theirs=$(ask "$(cat "$ANSWERS/$1")") mine=$(ask "$2")
  test -n "$mine" && test "$(wc -l <<<"$theirs")" = "$(wc -l <<<"$mine")" &&
    paste -d" " <(echo "$theirs") <(echo "$mine") |
    awk "{ d = \$2 - \$4; if (d < 0) d = -d; if (\$1 != \$3 || \$2 == \"NaN\" || d > \$4 / 100 + 0.0001) exit 1 }"
}
export -f ask same
MEMORY='100 * node_memory_MemAvailable_bytes / node_memory_MemTotal_bytes'
RATE='sum(rate(http_server_requests_seconds_count{job="shop"}[1m]))'
STATUS='sum by (status) (rate(http_server_requests_seconds_count{job="shop"}[1m]))'
export MEMORY RATE STATUS
# Some more requests than usual, a different number each time. Customers come at a steady pace, and
# without this, "the last 5 minutes" would give the same as "the last minute".
if up shop &>/dev/null; then
  # At most 40 s, also when the shop hangs.
  end=$((SECONDS + 40))
  for _ in $(seq $((RANDOM % 100 + 100))); do
    [ "$SECONDS" -lt "$end" ] || break
    curl -s -m 5 -o /dev/null http://127.0.0.1:8080/api/products/1
  done
  sleep 14
fi
# Right after a start (also the one at the end of the last check) there are no numbers yet.
for _ in $(seq 20); do
  NOW=$(($(date +%s) - 3))
  export NOW
  if ! up node &>/dev/null || ! up shop &>/dev/null; then break; fi
  if [ -n "$(ask "$MEMORY")" ] && [ -n "$(ask "$RATE")" ]; then break; fi
  sleep 1
done
for f in memory rate status; do
  if [ ! -s "$ANSWERS/$f.promql" ]; then info "There is no query in ~/answers/$f.promql yet."; fi
done
check "memory.promql: the available memory in percent" \
  'grep -q node_memory "$ANSWERS/memory.promql" && same memory.promql "$MEMORY"'
check "rate.promql: the shop's requests per second, as one number" \
  'same rate.promql "$RATE"'
check "status.promql: requests per second for each status" \
  'same status.promql "$STATUS"'

# Last, since it leaves a gap in the numbers.
if up node &>/dev/null; then
  trap 'systemctl start node_exporter; rm -f "$STOPPED"' EXIT
  : >"$STOPPED"
  systemctl stop node_exporter
  retry "node_exporter stops: Prometheus shows it as down" 20 'test "$(target node health)" = down'
  systemctl start node_exporter
  retry "it starts again: up" 20 'up node'
else
  check "node_exporter stops: Prometheus shows it as down (needs a running one first)" 'false'
fi
finish
