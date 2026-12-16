#!/usr/bin/env bash
# Lab 4.9 check. Commands are single-quoted on purpose (they run later, in check()).
# State and behaviour only; how the learner got there doesn't matter, as long as the data is the
# same (D40).
# shellcheck disable=SC2016
# shellcheck source=/dev/null
source /opt/devlab/lib/check.sh
# shellcheck source=/dev/null
source /opt/devlab/lib/k8s.sh
devlab_k8s_check_trap

export A=/var/lib/devlab/4.9-break-fix-pack
SUM_SQL=$(cat files/data-sum.sql)
export SUM_SQL
# ready <kind/name>: every pod the learner asked for (at least one) is up to date and ready.
ready() {
  kubectl -n prod get "$1" -o json | jq -e '.spec.replicas >= 1
    and .status.observedGeneration == .metadata.generation and .status.replicas == .spec.replicas
    and .status.updatedReplicas == .spec.replicas and .status.readyReplicas == .spec.replicas'
}
# runs <kind/name> <image>: the first container's image, with or without docker.io/library/.
runs() {
  test "$(kubectl -n prod get "$1" -o jsonpath='{.spec.template.spec.containers[0].image}' |
    sed 's#^docker.io/##; s#^library/##')" = "$2"
}
ask() { kubectl exec -n prod "$CLIENT" -- wget -qO- -T 3 "$1"; }
export -f ready runs ask
CLIENT=$(devlab_k8s_client prod) || CLIENT=""
export CLIENT

# answers <app> <message> <bash command>: asks only an app that is ready (a Service without pods
# costs a timeout for every request).
answers() {
  if ready "deployment/$1" >/dev/null 2>&1; then
    retry "$2" 4 "$3"
  else
    check "$2 (needs $1 ready first)" 'false'
  fi
}
retry "shop is ready" 8 'ready deployment/shop'
answers shop "http://shop/api/products lists the products" \
  'ask http://shop/api/products | jq -e "length >= 5"'
# Without DB_URL the shop starts too, with a database in memory: same products, no orders.
answers shop "http://shop/api/orders lists the orders from PostgreSQL" \
  'ask http://shop/api/orders | jq -e "length >= 40"'
retry "hello is ready" 4 'ready deployment/hello'
answers hello "http://hello/ answers from version 1.1" \
  'ask http://hello/ | grep -q "^Hello from go-hello 1\.1 on hello-"'
check "web is ready" 'ready deployment/web'
answers web "http://web/ answers" 'ask http://web/ | grep -qi "nginx"'
retry "report is ready" 4 'ready deployment/report'
check "report asks for some CPU, and for less than one" '
  q=$(kubectl -n prod get deployment report -o jsonpath="{.spec.template.spec.containers[0].resources.requests.cpu}")
  grep -qE "^[1-9][0-9]{0,2}m$|^0?\.[0-9]*[1-9][0-9]*$" <<<"$q"'
check "every app runs its released image" '
  runs deployment/shop registry.localhost:5000/shop:1.0 &&
    runs deployment/hello registry.localhost:5000/hello:1.1 &&
    runs deployment/web nginx:1.30-alpine && runs deployment/report alpine:3.25 &&
    runs statefulset/postgres postgres:17-alpine'
check "PostgreSQL is ready and still uses its volume" '
  ready statefulset/postgres && test -s "$A/claim" &&
    test "$(kubectl -n prod get pvc data-postgres-0 -o jsonpath="{.metadata.uid}")" = "$(cat "$A/claim")"'
check "all orders and products are still in the database" '
  test -s "$A/data" && test "$(kubectl -n prod exec postgres-0 -- psql -U shop -d shop -qtA -c "$SUM_SQL")" = "$(cat "$A/data")"'

# No restarts for 20 seconds: names, restart counts and readiness of the five apps' pods stay the
# same. A pod that the learner started to try something doesn't count.
pods() {
  kubectl -n prod get pods -l "app in (shop, hello, web, report, postgres)" -o json | jq -c '[.items[]
    | select(.metadata.deletionTimestamp == null)
    | [.metadata.name, (.status.containerStatuses[0] | .restartCount, .ready)]] | sort'
}
export -f pods
BEFORE=$(pods 2>/dev/null)
export BEFORE
if jq -e 'length >= 5 and all(.[]; .[2] == true)' <<<"$BEFORE" >/dev/null 2>&1; then
  sleep 20
  check "nothing in prod restarts for 20 seconds" 'test "$(pods)" = "$BEFORE"'
else
  check "nothing in prod restarts for 20 seconds (needs every pod ready first)" 'false'
fi
if [ ! -s /home/learner/answers/notes.md ]; then
  info "There are no notes in ~/answers/notes.md yet. What you saw, the cause, the fix: five minutes now save an hour next time."
fi
finish
