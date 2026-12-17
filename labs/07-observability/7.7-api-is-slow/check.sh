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

check "shop, nginx and the customers run, also after a restart, and some still follow the old link" '
  systemctl is-active shop nginx postgresql customers && test "$(systemctl is-enabled customers)" = enabled &&
  grep -q "^BROKEN_LINK=[0-9]" /etc/default/customers'
check "the monitoring runs: Prometheus, Alertmanager, Loki, Alloy, Grafana, node_exporter" \
  'systemctl is-active prometheus alertmanager loki alloy grafana-server node_exporter'
check "the backup still runs as it did: also after a restart, nice 19, 80 % of a CPU" '
  systemctl is-active backup && test "$(systemctl is-enabled backup)" = enabled &&
  test "$(systemctl show -p Nice --value backup)" = 19 && test "$(systemctl show -p CPUQuotaPerSecUSec --value backup)" = 800ms'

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
# What nginx complains about from now on.
ERRORS_FROM=$(($(stat -c %s /var/log/nginx/error.log 2>/dev/null || echo 0) + 1))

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
# Requests nginx tried to send elsewhere than to the shop: a short timeout or max_fails only hide them.
GONE=$(tail -c "+$ERRORS_FROM" /var/log/nginx/error.log 2>/dev/null | grep 'upstream: "' | grep -vc 'upstream: "http://\(127\.0\.0\.1\|localhost\):8080')
# A server in an upstream that isn't the shop, and isn't marked down or backup.
OTHER=$(nginx -T 2>/dev/null | grep -E '^[[:space:]]*server[[:space:]]+[^[:space:];]+:[0-9]+' |
  grep -vE '(127\.0\.0\.1|localhost):8080' | grep -vcE '[[:space:]](down|backup)[[:space:];]')
ORDER=$(awk '$1 == "order" { print $3 }' "$DIR/visits" | sort -n | awk '{ a[NR] = $1 } END { print a[int((NR + 1) / 2)] }')
export SLOW ALL ORDER GONE OTHER
info "The check sent $ALL requests; $SLOW took longer than a second. An order took ${ORDER:-?} s (median)."
# One slow answer is allowed: the real report runs at 03:00 and locks the products for 14 s.
check "for more than a minute, nobody waits longer than a second" 'test "$ALL" -gt 60 && test "$SLOW" -le 1'
check "all of them get an answer" '! awk "\$2 !~ /^20/" "$DIR/visits" | grep -q . && test -s "$DIR/visits"'
check "an order takes less than 0.15 seconds" 'awk -v o="${ORDER:-9}" "BEGIN { exit !(o < 0.15) }"'
check "nginx sends nobody to a server that is gone" 'test "$GONE" = 0 && test "$OTHER" = 0'

FIRST=$(cat /var/lib/devlab/7.7-api-is-slow/first-order 2>/dev/null)
export FIRST
# In one query each, because customers order at the same time. The balance of the check's order: the
# last one of the tax office's rows, minus every order of the product since. Orders in the same moment
# may have read the same balance, so a few off is fine; a trigger that doesn't look it up is far off.
check "every order is still written into stock_log, with the right balance, and nothing is missing there" '
  id=$(jq -er .id "$DIR/order") && test -n "$FIRST" &&
  test "$(devlab_pg_sql -d shop "select count(*) = 1 and abs(min(s.balance) - (select t.balance + coalesce((
      select sum(o.change) from stock_log o where o.product_id = 2 and o.id > t.id and o.id <= min(s.id)), 0)
      from stock_log t where t.product_id = 2 and t.note like '\''till %'\'' order by t.id desc limit 1)) <= 10
    from stock_log s where note = '\''order $id'\''")" = t &&
  test "$(devlab_pg_sql -d shop "select (select count(*) from stock_log where note like '\''till %'\'') = 6000000
    and (select count(*) from stock_log where note like '\''order %'\'') = (select count(*) from orders where id > $FIRST)")" = t'
check "the report still works when its time comes" '
  since=$(date +%s) && systemctl start nightly-report.service &&
  journalctl -u nightly-report --since "@$since" -o cat | grep -q "orders so far: [0-9]"'

# found <query>: does it find anything in the last 24 hours, in Prometheus or in Loki?
# A PromQL proof has to look at a real metric: vector(1) finds something too, and proves nothing.
METRICS=$(curl -s -m 20 "$DEVLAB_PROMETHEUS_URL/api/v1/label/__name__/values" | jq -r '.data[]?')
export METRICS
found() {
  local now
  now=$(date +%s)
  if grep -qwFf <(echo "$METRICS") <<<"$1" &&
    curl -sG -m 20 "$DEVLAB_PROMETHEUS_URL/api/v1/query_range" --data-urlencode "query=$1" -d "start=$((now - 86400))" \
      -d "end=$now" -d step=60 | jq -e '.data.result | length > 0'; then
    return 0
  fi
  # LogQL has a vector() too: a Loki proof has to select log lines.
  grep -qE '\{[^}]*[a-z_]+ *(=|=~) *["`][^"`]+["`]' <<<"$1" &&
    curl -sG -m 20 "$DEVLAB_LOKI_URL/loki/api/v1/query_range" --data-urlencode "query=$1" -d since=24h -d step=60 -d limit=5 |
    jq -e '.data.result | length > 0'
}
# The report as "cause<TAB>proof" lines. Allowed: list marks (1. or -), Cause/cause, a proof in `backticks`.
tr -d '\r' 2>/dev/null <"$REPORT" | awk '
  { sub(/^[[:space:]]*([-*]|[0-9]+[.)])?[[:space:]]*/, "") }
  tolower($0) ~ /^cause:/ { sub(/^[^:]*:[[:space:]]*/, ""); c = $0; next }
  tolower($0) ~ /^proof:/ { sub(/^[^:]*:[[:space:]]*/, ""); sub(/^`+/, ""); sub(/`+[[:space:]]*$/, ""); sub(/[[:space:]]+$/, "")
    if (c != "" && $0 != "") print c "\t" $0; c = "" }' >"$DIR/pairs"
export -f found
if [ ! -s "$REPORT" ]; then info "There is no ~/answers/report.txt yet (two lines for each cause: cause: … and proof: …)."; fi
# Each cause by its own line, with a query that finds something. One line for all three, so that a
# FAIL doesn't give away where to look.
# A line that names more than one of them names none. Whole words only: "reports" or "blocked" name nothing.
CAUSES=("nginx|shop2|192\.0\.2\.20|upstream" "report|timer|lock|locks|locked|03:00|every minute" "index|indexes|stock_log|trigger")
# names <cause line>: how many of the causes it names.
names() {
  local pattern count=0
  for pattern in "${CAUSES[@]}"; do
    if grep -qiwE "$pattern" <<<"$1"; then count=$((count + 1)); fi
  done
  echo "$count"
}
NAMED=0 USED=" "
for pattern in "${CAUSES[@]}"; do
  n=0
  while IFS=$'\t' read -r cause proof <&3; do
    n=$((n + 1))
    case "$USED" in *" $n "*) continue ;; esac
    if grep -qiwE "$pattern" <<<"$cause" && [ "$(names "$cause")" = 1 ] && found "$proof" >/dev/null 2>&1; then
      NAMED=$((NAMED + 1)) USED="$USED$n "
      break
    fi
  done 3<"$DIR/pairs"
done
PROOFS=$(cut -f2 "$DIR/pairs" | sort -u | grep -c .)
export NAMED PROOFS
if [ -s "$REPORT" ] && [ "$NAMED" -lt 3 ]; then
  info "The report has $NAMED of the three causes, each as a line cause: … and then a line proof: … with a query that finds something."
elif [ -s "$REPORT" ] && [ "$PROOFS" -lt 3 ]; then
  info "Each cause needs its own query: the report has only $PROOFS different ones."
fi
check "report.txt names the three causes, each with a query that finds something" 'test "$NAMED" = 3 && test "$PROOFS" -ge 3'
finish
