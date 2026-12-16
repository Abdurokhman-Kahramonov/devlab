#!/usr/bin/env bash
# Lab 4.5 check. Commands are single-quoted on purpose (they run later, in check()).
# References are read from the API; an order that survives both pods proves the rest (D40).
# shellcheck disable=SC2016
# shellcheck source=/dev/null
source /opt/devlab/lib/check.sh
# shellcheck source=/dev/null
source /opt/devlab/lib/k8s.sh
devlab_k8s_check_trap
# Leave nothing behind, also when the check is interrupted: it buys one sticker pack and brings it
# back. PostgreSQL may be on its way back at that moment. The file is for a check that was killed:
# the next one does it. The number alone isn't enough: before the lab is solved, the shop counts its
# orders in memory, so a number may belong to an order of the learner in PostgreSQL. Hence the time.
RECEIPT=/var/lib/devlab/4.5-config-secrets/order
read -r ORDER BOUGHT < <(cat "$RECEIPT" 2>/dev/null)
ours() {
  echo "id = $ORDER and product_id = 2 and quantity = 1
    and abs(extract(epoch from created_at - timestamptz '$BOUGHT')) < 0.01"
}
bring_back() {
  if [ -n "$ORDER" ] && [ -n "$BOUGHT" ]; then
    kubectl -n default rollout status statefulset/postgres --timeout=60s >/dev/null 2>&1
    sql "with gone as (delete from orders where $(ours) returning quantity)
      update products set stock = stock + gone.quantity from gone where id = 2" >/dev/null 2>&1 &&
      rm -f "$RECEIPT"
  fi
}
sql() { kubectl -n default exec postgres-0 -- psql -U shop -d shop -qtA -c "$1"; }
bring_back
ORDER="" BOUGHT=""
trap 'bring_back; devlab_k8s_check_cleanup' EXIT

PASSWORD=$(cat /var/lib/devlab/4.5-config-secrets/password 2>/dev/null)
CONFIG=$(kubectl -n default get configmap shop-config -o json 2>/dev/null) || CONFIG=null
SECRET=$(kubectl -n default get secret shop-db -o json 2>/dev/null) || SECRET=null
SHOP=$(kubectl -n default get deployment shop -o json 2>/dev/null) || SHOP=null
PG=$(kubectl -n default get statefulset postgres -o json 2>/dev/null) || PG=null
export PASSWORD CONFIG SECRET SHOP PG

# secret_value <key>: the decoded value, with a visible end so a trailing newline isn't lost.
secret_value() { jq -r --arg k "$1" '.data[$k] // "" | @base64d + "|"' <<<"$SECRET"; }
# from <workload JSON> <variable> <configMap|secret> <name> <value>: true if the first container's
# variable comes from that ConfigMap or Secret, by valueFrom or envFrom, and from a key that holds
# this value. PostgreSQL reads its variables only once, with an empty volume, so a wrong key there
# would show up much later. (A line break at the end of the Secret has its own message.)
from() {
  WANT=$5 jq -e --arg v "$2" --arg kind "$3" --arg name "$4" '
    (env[if $kind == "secret" then "SECRET" else "CONFIG" end] | fromjson | .data // {}) as $data
    | .spec.template.spec.containers[0]
    | [.env[]? | select(.name == $v)] as $own
    | (if ($own | length) > 0 then [$own[-1].valueFrom[$kind + "KeyRef"] | select(.name == $name) | .key]
      else [.envFrom[]? | select(.[$kind + "Ref"].name == $name) | .prefix // ""
        | . as $prefix | select($v | startswith($prefix)) | $v | ltrimstr($prefix)] end) as $keys
    | any($keys[]; $data[.] // empty | if $kind == "secret" then @base64d | rtrimstr("\n") else . end
      | . == env.WANT)' <<<"$1"
}
export -f secret_value from

check "the ConfigMap shop-config has DB_URL and LOG_FORMAT" '
  jq -e ".data.DB_URL == \"jdbc:postgresql://postgres:5432/shop\" and .data.LOG_FORMAT == \"plain\"" <<<"$CONFIG"'
check "the Secret shop-db has the database's username and password" '
  test -n "$PASSWORD" && test "$(secret_value username)" = "shop|" &&
    test "$(secret_value password)" = "$PASSWORD|"'
if [ "$(secret_value password)" = "$PASSWORD"$'\n|' ]; then
  info "The password in the Secret ends with a line break. echo adds one; use kubectl create secret with --from-literal, or echo -n before base64."
fi
check "the shop reads DB_URL and LOG_FORMAT from the ConfigMap" \
  'from "$SHOP" DB_URL configMap shop-config jdbc:postgresql://postgres:5432/shop &&
    from "$SHOP" LOG_FORMAT configMap shop-config plain'
check "the shop reads DB_USER and DB_PASSWORD from the Secret" \
  'from "$SHOP" DB_USER secret shop-db shop && from "$SHOP" DB_PASSWORD secret shop-db "$PASSWORD"'
check "PostgreSQL reads POSTGRES_USER and POSTGRES_PASSWORD from the Secret" \
  'from "$PG" POSTGRES_USER secret shop-db shop && from "$PG" POSTGRES_PASSWORD secret shop-db "$PASSWORD"'
# Annotations too: kubectl apply keeps a copy of the whole file in one of them.
has_password() {
  local all
  [ -n "$PASSWORD" ] || return 2
  all=$(kubectl get deployments,statefulsets,configmaps -A -o json) || return 2
  jq -e "[.items[] | ($1) | .. | strings | select(contains(env.PASSWORD))] | length > 0" <<<"$all"
}
export -f has_password
check "the password is in no Deployment, StatefulSet or ConfigMap" '
  has_password ".spec, .data, .metadata.annotations"; test $? = 1'
if has_password .metadata.annotations >/dev/null 2>&1; then
  info "The password stands in the annotation last-applied-configuration, a copy of your file from the last kubectl apply. Take it out of the file and apply the file again."
fi
if grep -lsF -- "$PASSWORD" /home/learner/k8s/* >/dev/null; then
  info "The password still stands in a file in ~/k8s/. In real life that folder goes into Git, for everyone to read."
fi

# running: both are complete and ready.
running() {
  kubectl -n default get deployment/shop statefulset/postgres -o json | jq -e '.items | length == 2
    and all(.[]; .status.observedGeneration == .metadata.generation and .status.replicas == .spec.replicas
      and .status.updatedReplicas == .spec.replicas and .status.readyReplicas == .spec.replicas)'
}
export -f running sql
retry "the shop and PostgreSQL are running and ready" 90 'running'

CLIENT=""
if running >/dev/null 2>&1 && CLIENT=$(devlab_k8s_client); then
  read -r ORDER BOUGHT < <(kubectl -n default exec "$CLIENT" -- wget -qO- -T 10 \
    --header 'Content-Type: application/json' --post-data '{"productId":2,"quantity":1}' \
    http://shop/api/orders 2>/dev/null |
    jq -r 'select((.id | type) == "number" and (.createdAt | test("^[0-9TZ:.+-]+$"))) | "\(.id) \(.createdAt)"' 2>/dev/null)
fi
if [ -n "$ORDER" ]; then echo "$ORDER $BOUGHT" >"$RECEIPT"; fi
export CLIENT ORDER
IN_DB=no
if [ -n "$ORDER" ] && [ "$(sql "select quantity from orders where $(ours)" 2>/dev/null)" = 1 ]; then
  IN_DB=yes
fi
export IN_DB
check "a new order is stored in PostgreSQL" 'test "$IN_DB" = yes'
if [ "$IN_DB" = yes ]; then
  # One after the other: a shop that starts without its database would crash and wait.
  kubectl -n default delete pod postgres-0 --timeout=60s >/dev/null 2>&1
  kubectl -n default rollout status statefulset/postgres --timeout=90s >/dev/null 2>&1
  kubectl -n default delete pod -l app=shop --timeout=60s >/dev/null 2>&1
  kubectl -n default rollout status deployment/shop --timeout=120s >/dev/null 2>&1
  retry "the order is still there after both pods were replaced" 30 '
    test "$(kubectl -n default exec "$CLIENT" -- wget -qO- -T 5 "http://shop/api/orders/$ORDER" | jq -r .id)" = "$ORDER"'
else
  check "the order is still there after both pods were replaced (needs an order in PostgreSQL first)" 'false'
fi
finish
