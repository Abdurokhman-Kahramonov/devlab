#!/usr/bin/env bash
# Lab 4.2 check. Commands are single-quoted on purpose (they run later, in check()).
# The cluster's state and behaviour decide (D40); the learner's files only have to match it.
# shellcheck disable=SC2016
# shellcheck source=/dev/null
source /opt/devlab/lib/check.sh
# shellcheck source=/dev/null
source /opt/devlab/lib/k8s.sh
devlab_k8s_check_trap

export IMAGE=registry.localhost:5000/hello:1.0
export FILES=/home/learner/k8s
# The Deployment and Service as JSON, or null.
DEPLOY=$(kubectl -n default get deployment hello -o json 2>/dev/null) || DEPLOY=null
SERVICE=$(kubectl -n default get service hello -o json 2>/dev/null) || SERVICE=null
export DEPLOY SERVICE

# ready_pods: names of the ready pods with the label app=hello that aren't being deleted.
ready_pods() {
  kubectl -n default get pods -l app=hello -o json | jq -r '.items[]
    | select(.metadata.deletionTimestamp == null)
    | select(any(.status.conditions[]?; .type == "Ready" and .status == "True")) | .metadata.name'
}
export -f ready_pods

check "the Deployment hello asks for 3 replicas of $IMAGE" '
  jq -e --arg i "$IMAGE" ".spec.replicas == 3 and .spec.template.spec.containers[0].image == \$i" <<<"$DEPLOY"'
check "its pods have the label app: hello" \
  'jq -e ".spec.template.metadata.labels.app == \"hello\"" <<<"$DEPLOY"'
check "the container requests 50m CPU and 32Mi memory" '
  jq -e ".spec.template.spec.containers[0].resources.requests
    | .cpu == \"50m\" and .memory == \"32Mi\"" <<<"$DEPLOY"'
check "the container has a memory limit of 64Mi" \
  'jq -e ".spec.template.spec.containers[0].resources.limits.memory == \"64Mi\"" <<<"$DEPLOY"'
retry "3 hello pods are ready" 30 \
  'test "$(kubectl -n default get deployment hello -o jsonpath="{.status.readyReplicas}")" = 3'
check "the Service hello (ClusterIP) sends port 80 to port 8080" '
  jq -e ".spec.type == \"ClusterIP\" and any(.spec.ports[]; .port == 80)" <<<"$SERVICE" || exit 1
  kubectl -n default get endpointslices -l kubernetes.io/service-name=hello -o json |
    jq -e "any(.items[].ports[]?; .port == 8080)"'
# The ready addresses the Service found.
endpoints() {
  kubectl -n default get endpointslices -l kubernetes.io/service-name=hello -o json 2>/dev/null |
    jq '[.items[].endpoints[]? | select(.conditions.ready) | .addresses[0]] | unique | length'
}
export -f endpoints
check "the Service finds all 3 pods" 'test "$(endpoints)" = 3'
if [ "$SERVICE" != null ] && [ "$(endpoints)" = 0 ]; then
  info "The Service finds no ready pod. Its selector must be the label of the pods: kubectl describe service hello shows both the Selector and the Endpoints."
fi

CLIENT=$(devlab_k8s_client) || CLIENT=""
export CLIENT
# 30 requests from another pod; Kubernetes spreads new connections over the pods at random, so all
# 30 reaching the same one doesn't happen with 3 pods.
check "another pod gets answers from http://hello/, from more than one hello pod" '
  test -n "$CLIENT" || exit 1
  out=$(kubectl -n default exec "$CLIENT" -- sh -c "for i in \$(seq 30); do wget -qO- -T 3 http://hello/ || echo FAILED; done")
  ! grep -q FAILED <<<"$out" && test "$(sort -u <<<"$out" | grep -c "^Hello from go-hello 1.0 on hello-")" -ge 2'

# Self-healing: only when the Deployment is complete, so a broken one isn't made worse.
VICTIM=$(ready_pods 2>/dev/null | head -n 1)
export VICTIM
if [ -n "$VICTIM" ] && [ "$(ready_pods | wc -l)" = 3 ]; then
  kubectl -n default delete pod "$VICTIM" --wait=false >/dev/null 2>&1
  retry "after one pod is deleted, 3 are ready again within a minute" 60 \
    'test "$(ready_pods | grep -vxF "$VICTIM" | wc -l)" = 3'
else
  check "after one pod is deleted, 3 are ready again within a minute (needs 3 ready pods first)" 'false'
fi

check "the files in ~/k8s match the cluster (kubectl diff -f ~/k8s/ shows nothing)" '
  ls "$FILES"/*.yaml "$FILES"/*.yml 2>/dev/null | grep -q . || exit 1
  grep -qE "^[ -]*kind: *[\"'"'"']?Deployment\b" "$FILES"/*.y*ml || exit 1
  grep -qE "^[ -]*kind: *[\"'"'"']?Service\b" "$FILES"/*.y*ml || exit 1
  kubectl -n default diff -f "$FILES"'
finish
