#!/usr/bin/env bash
# Lab 4.8 check. Commands are single-quoted on purpose (they run later, in check()).
# Quota and defaults are proven with server-side dry runs: the API decides, nothing is created (D40).
# shellcheck disable=SC2016
# shellcheck source=/dev/null
source /opt/devlab/lib/check.sh
# shellcheck source=/dev/null
source /opt/devlab/lib/k8s.sh
devlab_k8s_check_trap

export NODE=k3d-devlab-agent-1
# dry_pod <name> <resources, JSON>: asks the API to create a pod in team-b, without doing it.
dry_pod() {
  jq -n --arg name "$1" --argjson r "$2" '{ apiVersion: "v1", kind: "Pod", metadata: { name: $name },
    spec: { containers: [{ name: "c", image: "alpine:3.25", resources: $r }] } }' |
    kubectl -n team-b create --dry-run=server -o json -f - 2>&1
}
export -f dry_pod

retry "hello runs with 3 ready pods in team-a" 8 '
  kubectl -n team-a get deployment hello -o json |
    jq -e ".spec.replicas == 3 and .status.readyReplicas == 3"'
CLIENT=$(devlab_k8s_client) || CLIENT=""
export CLIENT
check "hello answers at http://hello.team-a/" \
  'kubectl exec "$CLIENT" -- wget -qO- -T 5 http://hello.team-a/ | grep -q "^Hello from go-hello"'
retry "report runs in team-b" 5 \
  'test "$(kubectl -n team-b get deployment report -o jsonpath="{.status.readyReplicas}")" = 1'
check "hello and report are gone from the namespace default" '
  all=$(kubectl -n default get deployments,services -o json) || exit 1
  jq -e "[.items[].metadata.name | select(. == \"hello\" or . == \"report\")] | length == 0" <<<"$all"'
check "the ResourceQuota team-b allows 5 pods, 500m CPU and 512Mi memory" '
  kubectl -n team-b get resourcequota team-b -o json | jq -e ".spec.hard
    | .pods == \"5\" and .[\"requests.cpu\"] == \"500m\" and .[\"requests.memory\"] == \"512Mi\""'
check "a pod in team-b that asks for too much is refused" '
  dry_pod devlab-check-big "{\"requests\":{\"cpu\":\"600m\",\"memory\":\"32Mi\"},\"limits\":{\"cpu\":\"600m\",\"memory\":\"32Mi\"}}" |
    grep -q "exceeded quota"'
check "a pod in team-b without settings gets the defaults of the LimitRange" '
  kubectl -n team-b get limitrange defaults || exit 1
  dry_pod devlab-check-plain "{}" | jq -e ".spec.containers[0].resources
    | .requests.cpu == \"50m\" and .requests.memory == \"32Mi\"
    and .limits.cpu == \"200m\" and .limits.memory == \"64Mi\""'
retry "the PodDisruptionBudget hello lets one pod of hello be missing at a time" 5 '
  kubectl -n team-a get poddisruptionbudget hello -o json | jq -e ".status
    | .expectedPods == 3 and .desiredHealthy == 2 and .disruptionsAllowed == 1"'
check "the node $NODE takes no new pods (cordoned)" \
  'test "$(kubectl get node "$NODE" -o jsonpath="{.spec.unschedulable}")" = true'
retry "only pods of DaemonSets are left on $NODE" 8 '
  left=$(kubectl get pods -A --field-selector "spec.nodeName=$NODE" -o json) || exit 1
  jq -e "[.items[] | select(.status.phase == \"Running\" or .status.phase == \"Pending\")
    | select(any(.metadata.ownerReferences[]?; .kind == \"DaemonSet\") | not)] | length == 0" <<<"$left"'
OTHERS=$(kubectl get nodes -o json 2>/dev/null | jq -r --arg n "$NODE" \
  '[.items[] | select(.metadata.name != $n and .spec.unschedulable) | .metadata.name] | join(", ")')
if [ -n "$OTHERS" ]; then
  info "Also cordoned: $OTHERS. Only $NODE needs maintenance; kubectl uncordon brings the others back."
fi
finish
