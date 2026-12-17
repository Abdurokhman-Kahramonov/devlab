#!/usr/bin/env bash
# Lab 7.5 check. Commands are single-quoted on purpose (they run later, in check()).
# The dashboard is read from a second Grafana with an empty data folder, which gets only the
# learner's files. Its panels' queries run through that Grafana too, and are compared with the
# check's own at the same moment, while shop is slow and has errors.
# shellcheck disable=SC2016
# shellcheck source=/dev/null
source /opt/devlab/lib/check.sh
# shellcheck source=/dev/null
source /opt/devlab/lib/mon.sh
NEW=http://127.0.0.1:13001
LOGIN=learner:$DEVLAB_GRAFANA_LEARNER_PASSWORD
export NEW LOGIN

# shown <url>: the dashboard "Shop" of this Grafana, if it comes from a file.
shown() {
  local uid
  for uid in $(curl -s -m 10 -u "$LOGIN" "$1/api/search?type=dash-db&query=Shop" |
    jq -r '.[] | select(.title | ascii_downcase == "shop") | .uid'); do
    curl -s -m 10 -u "$LOGIN" "$1/api/dashboards/uid/$uid" | jq -ce 'select(.meta.provisioned)' && return 0
  done
  return 1
}
export -f shown

finish_check() {
  systemctl stop devlab-check-grafana.service 2>/dev/null
  devlab_mon_chaos_off 2>/dev/null
  systemctl stop devlab-chaos-off.timer 2>/dev/null
}
trap finish_check EXIT
finish_check

retry "Grafana and Prometheus run, and the shop is watched" 20 '
  curl -fs -m 5 -o /dev/null "$DEVLAB_GRAFANA_URL/api/health" &&
  curl -sG -m 5 "$DEVLAB_PROMETHEUS_URL/api/v1/query" --data-urlencode "query=up{job=\"shop\"}" |
    jq -e ".data.result[0].value[1] == \"1\""'
if [ "$(curl -s -m 5 -o /dev/null -w '%{http_code}' -u "$LOGIN" "$DEVLAB_GRAFANA_URL/api/user")" = 401 ]; then
  info "Grafana's password is not learner-devlab any more. Reset it: sudo grafana cli --homepath /usr/share/grafana --config /etc/grafana/grafana.ini admin reset-admin-password learner-devlab"
fi
check "the running Grafana shows the dashboard Shop from a file" 'shown "$DEVLAB_GRAFANA_URL"'

# Systemd removes the private /tmp, and stops this Grafana even when the check is killed.
systemd-run --quiet --collect --unit=devlab-check-grafana --uid=grafana --gid=grafana \
  -p WorkingDirectory=/usr/share/grafana -p PrivateTmp=true -p ProtectHome=true -p RuntimeMaxSec=200 \
  -E GF_PATHS_DATA=/tmp/data -E GF_PATHS_LOGS=/tmp/logs -E GF_SERVER_HTTP_PORT=13001 \
  -E "GF_SECURITY_ADMIN_USER=learner" -E "GF_SECURITY_ADMIN_PASSWORD=$DEVLAB_GRAFANA_LEARNER_PASSWORD" \
  /usr/share/grafana/bin/grafana server --config=/etc/grafana/grafana.ini \
  cfg:default.paths.provisioning=/etc/grafana/provisioning >/dev/null 2>&1
for _ in $(seq 60); do
  if curl -fs -m 2 -o /dev/null "$NEW/api/health"; then break; fi
  sleep 1
done
check "a new, empty Grafana gets a Prometheus data source from your files" '
  curl -s -m 10 -u "$LOGIN" "$NEW/api/datasources" | jq -e "any(.[]; .type == \"prometheus\")"'
for _ in $(seq 10); do
  DASHBOARD=$(shown "$NEW") && break
  sleep 1
done
export DASHBOARD
check "and the dashboard Shop" 'test -n "$DASHBOARD"'

SOURCES=$(curl -s -m 10 -u "$LOGIN" "$NEW/api/datasources")
export SOURCES
# A data source clicked together in the UI gets a random uid: a fresh Grafana doesn't know it.
UNKNOWN=$(jq -r --argjson s "${SOURCES:-[]}" '[.dashboard | .. | objects | .datasource? | objects | .uid // empty
  | select(startswith("$") | not)] - [$s[]?.uid] | unique | join(", ")' <<<"${DASHBOARD:-null}" 2>/dev/null)
if [ -n "$UNKNOWN" ]; then
  info "Your panels use a data source with the uid $UNKNOWN, which your files don't make. Give the data source a fixed uid: in its file."
fi

# panel <title>: the only panel with this title, wherever it is (also inside a row).
panel() {
  jq -ce --arg t "$1" '[.dashboard | .. | objects | select((.targets? | type) == "array" and
    (.title? // "" | ascii_downcase) == ($t | ascii_downcase))] | select(length == 1) | .[0]' <<<"$DASHBOARD"
}
unit() { panel "$1" | jq -re '.fieldConfig.defaults.unit // empty'; }
# shown_value <title>: what its query gives at the moment NOW, in the base unit (seconds, bytes,
# percent). Fails unless the panel has one query with one line.
shown_value() {
  local answer factor=1
  answer=$(panel "$1" | jq -ce --argjson now "$NOW" --argjson d "$DASHBOARD" --argjson sources "$SOURCES" '
    def current: (.current.value // "") | if type == "array" then join("|") else tostring end
      | if . == "$__all" then ".+" else . end;
    def vars: reduce ($d.dashboard.templating.list[]?) as $v (.;
      gsub("\\$\\{" + $v.name + "(:[a-z]+)?\\}|\\$" + $v.name + "\\b"; $v | current));
    . as $p | [.targets[] | select(.hide != true)] | select(length == 1) | .[0]
    # Without a data source: the default one. Old dashboards name it, new ones have its uid.
    | .datasource = ((.datasource // $p.datasource) as $s
      | if $s == null then {uid: ([$sources[] | select(.isDefault)][0].uid)}
        elif ($s | type) == "string" then {uid: ([$sources[] | select(.name == $s)][0].uid)}
        else $s | .uid |= ((. // "") | vars) end)
    | .refId = "A" | .instant = true | .range = false | .format = "time_series" | .intervalMs = 5000 | .expr |= vars
    | {from: ($now - 900000 | tostring), to: ($now | tostring), queries: [.]}' |
    curl -s -m 20 -u "$LOGIN" -H 'Content-Type: application/json' -d @- "$NEW/api/ds/query" |
    jq -re '[.results.A.frames[]? | select(.data.values | length > 1)] | select(length == 1) | .[0].data.values[-1][-1]') ||
    return 1
  case "$(unit "$1")" in
  percentunit) factor=100 ;;
  ms) factor=0.001 ;;
  esac
  awk -v v="$answer" -v f="$factor" 'BEGIN { printf "%.9f\n", v * f }'
}
# real_value <query>: the check's own, at the same moment.
real_value() {
  curl -sG -m 10 "$DEVLAB_PROMETHEUS_URL/api/v1/query" --data-urlencode "query=$1" \
    --data-urlencode "time=$((NOW / 1000))" | jq -re '.data.result[0].value[1]'
}
# right <title> <query>: both values are the same, within 2 %.
right() {
  local mine theirs
  theirs=$(shown_value "$1") && mine=$(real_value "$2") &&
    awk -v a="$theirs" -v b="$mine" 'BEGIN { d = a - b; if (d < 0) d = -d; exit !(b > 0 && d <= b / 50) }'
}
export -f panel unit shown_value real_value right

for title in Requests Errors p95 Memory; do
  if [ -n "$DASHBOARD" ] && ! panel "$title" >/dev/null; then info "There is no panel \"$title\", or more than one."; fi
done
check "the units: percent, time, bytes" '
  [[ "$(unit Errors)" =~ ^percent(unit)?$ && "$(unit p95)" =~ ^m?s$ && "$(unit Memory)" =~ ^(dec)?bytes$ ]]'

# Slow answers, errors and more requests than usual, a different number each time: the four numbers are
# then easy to tell from similar ones, such as those of the last five minutes.
if [ -n "$DASHBOARD" ]; then
  if ! { devlab_mon_chaos 'slow?ms=120' && sleep 8 && devlab_mon_chaos 'errors?percent=30'; }; then
    info "The check couldn't make the shop slow and faulty. That isn't your mistake: run the check again."
  fi
  seq $((RANDOM % 100 + 100)) | xargs -P 10 -I{} curl -s -m 5 -o /dev/null http://127.0.0.1:8080/api/products/1
  sleep 14
fi
NOW=$((($(date +%s) - 3) * 1000))
export NOW
export REQUESTS='sum(rate(http_server_requests_seconds_count{job="shop"}[1m]))'
export ERRORS='100 * sum(rate(http_server_requests_seconds_count{job="shop",status=~"5.."}[1m])) / sum(rate(http_server_requests_seconds_count{job="shop"}[1m]))'
export P95='histogram_quantile(0.95, sum by (le) (rate(http_server_requests_seconds_bucket{job="shop"}[1m])))'
export HEAP='sum(jvm_memory_used_bytes{job="shop",area="heap"})'
check "panel Requests: answers per second" 'right Requests "$REQUESTS"'
check "panel Errors: the share of 5xx in percent" 'right Errors "$ERRORS"'
check "panel p95: the 95th percentile of the duration" 'right p95 "$P95"'
check "panel Memory: the heap of Java" 'right Memory "$HEAP"'
finish
