#!/usr/bin/env bash
# Lab 4.1: the commands a learner would use, as the learner.
set -euo pipefail
sudo -iu learner bash -euo pipefail <<'LEARNER'
log_token=""
while read -r ns pod; do
  line=$(kubectl logs -n "$ns" "$pod" | sed -n 's/^session token: //p')
  if [ -n "$line" ]; then log_token=$line; fi
done < <(kubectl get pods -A --no-headers | awk '$1 != "kube-system" { print $1, $2 }')
{
  echo "control-plane=$(kubectl get nodes --no-headers | awk '$3 ~ /control-plane/ { print $1 }')"
  echo "version=$(kubectl get nodes --no-headers | awk 'NR == 1 { print $5 }')"
  echo "nodes=$(kubectl get nodes --no-headers | wc -l)"
  echo "log-token=$log_token"
  echo "locker-code=$(kubectl get pods -A -l find=me -o jsonpath='{.items[0].metadata.annotations.locker-code}')"
} >~/answers/cluster.txt
kubectl run hello --image=nginx:1.30-alpine
kubectl wait --for=condition=Ready pod/hello --timeout=60s
LEARNER
