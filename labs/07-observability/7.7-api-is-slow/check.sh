#!/usr/bin/env bash
# Lab 7.7 check. Commands are single-quoted on purpose (they run later, in check()).
# By result: the check restarts shop and nginx, then is a customer for more than a minute, so that
# everything that happens "every minute" happens at least once.
# shellcheck disable=SC2016
# shellcheck source=/dev/null
source /opt/devlab/lib/check.sh
# shellcheck source=/dev/null
source /opt/devlab/lib/mon.sh
DIR=$(mktemp -d)
trap 'rm -rf "${DIR:?}"' EXIT
REPORT=/home/learner/answers/report.txt
export DIR REPORT
export -f devlab_pg_sql

check "shop, nginx and the customers run" 'systemctl is-active shop nginx postgresql customers'
check "the monitoring runs: Prometheus, Alertmanager, Loki, Alloy, Grafana, node_exporter" \
  'systemctl is-active prometheus alertmanager loki alloy grafana-server node_exporter'
check "the backup still runs, also after a restart, and leaves the CPU to others" '
  systemctl is-active backup && test "$(systemctl is-enabled backup)" = enabled && test "$(systemctl show -p Nice --value backup)" = 19'

# next_run: when the timer runs next, as hour:minute.
next_run() { date -d "$(systemctl show -p NextElapseUSecRealtime --value nightly-report.timer)" +%H:%M; }
export -f next_run
check "the report is planned for 03:00, every night" \
  'systemctl is-active nightly-report.timer && test "$(systemctl is-enabled nightly-report.timer)" = enabled && test "$(next_run)" = 03:00'

# As after a restart of the server: only what is written down counts.
systemctl daemon-reload
systemctl restart shop nginx 2>/dev/null
devlab_wait_shop 90 >/dev/null 2>&1
sleep 3

# visit <seconds>: looks at products and orders for that long; one line per request: what, status, time.
# Stops early when it is clearly slow.
visit() {
  local end=$((SECONDS + $1)) n=0 slow=0 line
  while [ "$SECONDS" -lt "$end" ] && [ "$slow" -lt 6 ]; do
    n=$((n + 1))
    if [ $((n % 4)) = 0 ]; then
      line="order $(curl -s -m 20 -o "$DIR/order" -w '%{http_code} %{time_total}' -H 'Content-Type: application/json' \
        -d '{"productId":2,"quantity":1}' http://localhost/api/orders)"
    else
      line="look $(curl -s -m 20 -o /dev/null -w '%{http_code} %{time_total}' "http://localhost/api/products/$((n % 4))")"
    fi
    echo "$line" >>"$DIR/visits"
    if awk -v l="$line" 'BEGIN { split(l, a, " "); exit !(a[3] > 1) }'; then slow=$((slow + 1)); fi
    sleep 0.3
  done
}
: >"$DIR/visits"
visit 75
SLOW=$(awk '$3 > 1' "$DIR/visits" | wc -l) ALL=$(wc -l <"$DIR/visits")
ORDER=$(awk '$1 == "order" { print $3 }' "$DIR/visits" | sort -n | awk '{ a[NR] = $1 } END { print a[int((NR + 1) / 2)] }')
export SLOW ALL ORDER
info "The check sent $ALL requests; $SLOW took longer than a second. An order took ${ORDER:-?} s (median)."
# One slow answer is allowed: the real report runs at 03:00 and locks the products for 14 s.
check "for more than a minute, nobody waits longer than a second" 'test "$ALL" -gt 60 && test "$SLOW" -le 1'
check "all of them get an answer" '! awk "\$2 !~ /^20/" "$DIR/visits" | grep -q . && test -s "$DIR/visits"'
check "an order takes less than 0.3 seconds" 'awk -v o="${ORDER:-9}" "BEGIN { exit !(o < 0.3) }"'

check "every order is still written into stock_log, and nothing is missing there" '
  id=$(jq -er .id "$DIR/order") &&
  test "$(devlab_pg_sql -d shop "select count(*) from stock_log where note = '\''order $id'\''")" = 1 &&
  test "$(devlab_pg_sql -d shop "select count(*) from stock_log where note like '\''till %'\''")" = 6000000'
check "the report still works when its time comes" '
  since=$(date +%s) && systemctl start nightly-report.service &&
  journalctl -u nightly-report --since "@$since" -o cat | grep -q "orders so far: [0-9]"'

# found <query>: does it find anything in the last six hours, in Prometheus or in Loki?
# A PromQL proof has to look at a real metric: vector(1) finds something too, and proves nothing.
METRICS=$(curl -s -m 20 "$DEVLAB_PROMETHEUS_URL/api/v1/label/__name__/values" | jq -r '.data[]?')
export METRICS
found() {
  local now
  now=$(date +%s)
  if grep -qwFf <(echo "$METRICS") <<<"$1" &&
    curl -sG -m 20 "$DEVLAB_PROMETHEUS_URL/api/v1/query_range" --data-urlencode "query=$1" -d "start=$((now - 21600))" \
      -d "end=$now" -d step=60 | jq -e '.data.result | length > 0'; then
    return 0
  fi
  # LogQL has a vector() too: a Loki proof has to select log lines.
  grep -qE '\{[^}]*[a-z_]+ *(=|=~) *"[^"]+"' <<<"$1" &&
    curl -sG -m 20 "$DEVLAB_LOKI_URL/loki/api/v1/query_range" --data-urlencode "query=$1" -d since=6h -d step=60 -d limit=5 |
    jq -e '.data.result | length > 0'
}
# reported <pattern>: a cause that names it, with a query that finds something.
reported() {
  local cause proof
  while IFS=$'\t' read -r cause proof; do
    if grep -qiE "$1" <<<"$cause" && found "$proof"; then return 0; fi
  done < <(tr -d '\r' <"$REPORT" | awk '/^[[:space:]]*[Cc]ause:/ { sub(/^[^:]*:[[:space:]]*/, ""); c = $0 }
    /^[[:space:]]*[Pp]roof:/ { sub(/^[^:]*:[[:space:]]*/, ""); if (c != "") print c "\t" $0; c = "" }')
  return 1
}
export -f found reported
if [ ! -s "$REPORT" ]; then info "There is no ~/answers/report.txt yet (two lines for each cause: cause: … and proof: …)."; fi
# One line for all three, so that a FAIL doesn't give away where to look.
NAMED=0
for cause in "nginx|shop2|192\.0\.2\.20|upstream" "report" "index|stock_log|trigger"; do
  if reported "$cause" >/dev/null 2>&1; then NAMED=$((NAMED + 1)); fi
done
# Three causes, three different proofs.
PROOFS=$(tr -d '\r' 2>/dev/null <"$REPORT" | sed -n 's/^[[:space:]]*[Pp]roof:[[:space:]]*//p' | sed 's/[[:space:]]*$//' | sort -u | grep -c .)
export NAMED PROOFS
if [ -s "$REPORT" ] && [ "$NAMED" -lt 3 ]; then
  info "The report has $NAMED of the three causes with a query that finds something."
elif [ -s "$REPORT" ] && [ "$PROOFS" -lt 3 ]; then
  info "Each cause needs its own query: the report has only $PROOFS different ones."
fi
check "report.txt names the three causes, each with a query that finds something" 'test "$NAMED" = 3 && test "$PROOFS" -ge 3'
finish
