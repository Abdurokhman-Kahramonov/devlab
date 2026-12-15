#!/usr/bin/env bash
# Lab 4.9 (k8s, boss): namespace prod with a healthy PostgreSQL that holds orders, and four broken
# apps: shop (a misspelt key in its Secret), hello (a tag that doesn't exist), web (the Service's
# selector matches nothing), report (asks for 50 CPUs). Safe to run more than once.
set -euo pipefail
# shellcheck source=/dev/null
source /opt/devlab/lib/k8s.sh

ANSWERS=/var/lib/devlab/4.9-break-fix-pack
FILES=/home/learner/k8s

devlab_k8s_reset
rm -rf "$ANSWERS"
install -d -m 700 "$ANSWERS"
# `head` closes the pipe early; under pipefail that would be the pipeline's status.
password=tea-$(tr -dc 'a-z0-9' </dev/urandom | head -c 12 || true)

devlab_k8s_learner_files k8s postgres.yaml shop.yaml hello.yaml web.yaml report.yaml RELEASES.md
devlab_k8s_learner_files practice demo.yaml
kubectl create namespace prod >/dev/null

echo "Starting the database and the shop..."
kubectl -n prod create secret generic postgres-login --from-literal=POSTGRES_DB=shop \
  --from-literal=POSTGRES_USER=shop --from-literal=POSTGRES_PASSWORD="$password" >/dev/null
kubectl -n prod create secret generic shop-db --from-literal=DB_USER=shop \
  --from-literal=DB_PASSWORD="$password" >/dev/null
kubectl apply -f "$FILES/postgres.yaml" >/dev/null
kubectl -n prod rollout status statefulset/postgres --timeout=120s >/dev/null
kubectl apply -f "$FILES/shop.yaml" >/dev/null
# The shop creates its tables at its first start.
kubectl -n prod rollout status deployment/shop --timeout=240s >/dev/null

# 40 orders of the last weeks, and what must still be there at the end.
sql() { kubectl -n prod exec postgres-0 -- psql -U shop -d shop -qtA -v ON_ERROR_STOP=1 -c "$1"; }
sql "insert into orders (product_id, quantity, total_cents, created_at)
  select p.id, n.quantity, n.quantity * p.price_cents, now() - n.i * interval '7 hours'
  from (select i, 1 + floor(random() * 5)::int as quantity, 1 + i % 5 as product
        from generate_series(1, 40) i) n join products p on p.id = n.product
  order by n.i desc"
sql "$(cat files/data-sum.sql)" >"$ANSWERS/data"
grep -q '^40|' "$ANSWERS/data"
kubectl -n prod get pvc data-postgres-0 -o jsonpath='{.metadata.uid}' >"$ANSWERS/claim"

echo "Breaking things..."
# The Secret's value stays right; only the name of the key changes.
kubectl -n prod delete secret shop-db >/dev/null
kubectl -n prod create secret generic shop-db --from-literal=DB_USER=shop \
  --from-literal=DB_PASWORD="$password" >/dev/null
kubectl -n prod delete pod -l app=shop >/dev/null
kubectl apply -f "$FILES/hello.yaml" -f "$FILES/web.yaml" -f "$FILES/report.yaml" >/dev/null
kubectl -n prod rollout status deployment/web --timeout=120s >/dev/null
# Wait until the shop has really crashed once, so the learner finds the fault at first sight.
for _ in $(seq 120); do
  restarts=$(kubectl -n prod get pods -l app=shop -o jsonpath='{.items[0].status.containerStatuses[0].restartCount}')
  [ "${restarts:-0}" -ge 1 ] && break
  sleep 1
done
[ "${restarts:-0}" -ge 1 ]

echo "Lab ready: the namespace prod has four broken apps and a healthy database."
