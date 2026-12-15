#!/usr/bin/env bash
# Lab 4.5 (k8s): PostgreSQL (StatefulSet with a volume claim) and shop, which still uses its
# in-memory database. The random password stands in both files. Safe to run more than once.
set -euo pipefail
# shellcheck source=/dev/null
source /opt/devlab/lib/k8s.sh

ANSWERS=/var/lib/devlab/4.5-config-secrets
FILES=/home/learner/k8s

devlab_k8s_reset
# `head` closes the pipe early; under pipefail that would be the pipeline's status.
password=tea-$(tr -dc 'a-z0-9' </dev/urandom | head -c 12 || true)
rm -rf "$ANSWERS"
install -d -m 700 "$ANSWERS"
printf '%s' "$password" >"$ANSWERS/password"

devlab_k8s_learner_files k8s postgres.yaml shop.yaml
devlab_k8s_learner_files practice demo.yaml
sed -i "s/CHANGED-BY-SETUP/$password/" "$FILES/postgres.yaml" "$FILES/shop.yaml"
kubectl apply -f "$FILES/" >/dev/null
kubectl rollout status statefulset/postgres --timeout=120s >/dev/null
echo "Waiting for the shop to start..."
kubectl rollout status deployment/shop --timeout=180s >/dev/null

echo "Lab ready: PostgreSQL and the shop run from ~/k8s/; the shop doesn't use PostgreSQL yet."
