#!/usr/bin/env bash
# Lab 4.1 check. Commands are single-quoted on purpose (they run later, in check()).
# The node answers are compared with the cluster's own values (D40).
# shellcheck disable=SC2016
# shellcheck source=/dev/null
source /opt/devlab/lib/check.sh
# shellcheck source=/dev/null
source /opt/devlab/lib/k8s.sh

export A=/var/lib/devlab/4.1-explore-cluster
export FILE=/home/learner/answers/cluster.txt
# answer <key>: the value after "key=" (the last one, spaces ignored).
answer() { sed -n "s/^[[:space:]]*$1[[:space:]]*=//p" "$FILE" 2>/dev/null | tail -n 1 | tr -d '[:space:]'; }
export -f answer

if [ ! -f "$FILE" ]; then
  info "There is no ~/answers/cluster.txt yet (five lines like nodes=…)."
fi
check "control-plane: the name of the control-plane node" '
  v=$(kubectl get nodes -l node-role.kubernetes.io/control-plane -o jsonpath="{.items[*].metadata.name}")
  test -n "$v" && test "$(answer control-plane)" = "$v"'
check "version: the Kubernetes version of the nodes" '
  v=$(kubectl get nodes -o jsonpath="{.items[0].status.nodeInfo.kubeletVersion}")
  a=$(answer version)
  test -n "$v" && test -n "$a" && { test "v${a#v}" = "$v" || test "v${a#v}" = "${v%%+*}"; }'
check "nodes: how many nodes the cluster has" \
  'test "$(answer nodes)" = "$(kubectl get nodes --no-headers | wc -l)"'
check "log-token: the LOG-… token from a pod's log" \
  'test -s "$A/log-token" && test "$(answer log-token)" = "$(cat "$A/log-token")"'
check "locker-code: the annotation on the pod with the label find=me" \
  'test -s "$A/locker-code" && test "$(answer locker-code)" = "$(cat "$A/locker-code")"'
check "a pod named hello in the namespace default uses the image nginx:1.30-alpine" '
  test "$(kubectl -n default get pod hello -o jsonpath="{.spec.containers[0].image}" |
    sed "s#^docker.io/##; s#^library/##")" = nginx:1.30-alpine'
retry "the pod hello is running and ready" 20 \
  'kubectl -n default wait --for=condition=Ready pod/hello --timeout=1s'
if ! kubectl -n default get pod hello >/dev/null 2>&1; then
  other=$(kubectl get pods -A -o json | jq -r '[.items[] | select(.metadata.name == "hello") | .metadata.namespace][0] // empty')
  if [ -n "$other" ]; then
    info "There is a pod hello in the namespace $other; the task asks for the namespace default."
  fi
fi
finish
