#!/usr/bin/env bash
# Lab 4.1 (k8s): a clean cluster with a few small pods in three namespaces with random names. One
# pod printed a token to its log; another has the label find=me and an annotation locker-code.
# Safe to run more than once.
set -euo pipefail
# shellcheck source=/dev/null
source /opt/devlab/lib/k8s.sh

LAB=4.1-explore-cluster
ANSWERS=/var/lib/devlab/$LAB

devlab_k8s_reset

# `head` closes the pipe early; under pipefail that would be the pipeline's status.
rand() { tr -dc 'a-z0-9' </dev/urandom | head -c "$1" || true; }
log_token=LOG-$(rand 10)
locker_code=$(rand 8)
rm -rf "$ANSWERS"
install -d -m 700 "$ANSWERS"
printf '%s\n' "$log_token" >"$ANSWERS/log-token"
printf '%s\n' "$locker_code" >"$ANSWERS/locker-code"

# Three teams in random order, so the pods to find are somewhere else in every attempt.
mapfile -t teams < <(printf '%s\n' billing stock website orders mailer | shuf -n 3)
suffix=$(rand 4)
# pod <namespace> <name> <labels, YAML> <annotations, YAML> <log line>
pod() {
  cat <<YAML
---
apiVersion: v1
kind: Pod
metadata:
  name: $2
  namespace: $1
  labels: $3
  annotations: $4
spec:
  terminationGracePeriodSeconds: 1
  containers:
    - name: app
      image: alpine:3.25
      command: ["sh", "-c", "echo '$2 starting'; echo '$5'; echo ready; exec sleep infinity"]
      resources: { requests: { cpu: 5m, memory: 8Mi } }
YAML
}
for team in "${teams[@]}"; do kubectl create namespace "$team-$suffix" >/dev/null; done
{
  pod "${teams[0]}-$suffix" "${teams[0]}-worker" '{ app: worker }' '{}' 'queue is empty'
  pod "${teams[1]}-$suffix" "${teams[1]}-api" '{ app: api }' '{}' "session token: $log_token"
  pod "${teams[1]}-$suffix" "${teams[1]}-cache" '{ app: cache }' '{}' 'cache warmed up'
  pod "${teams[2]}-$suffix" "${teams[2]}-report" '{ app: report, find: me }' \
    "{ locker-code: \"$locker_code\" }" 'no reports today'
} | kubectl apply -f - >/dev/null
for team in "${teams[@]}"; do
  kubectl -n "$team-$suffix" wait --for=condition=Ready pod --all --timeout=120s >/dev/null
done

echo "Lab ready: a three-node cluster with pods in three unknown namespaces, an empty ~/answers."
