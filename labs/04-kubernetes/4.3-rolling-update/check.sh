#!/usr/bin/env bash
# Lab 4.3 check. Commands are single-quoted on purpose (they run later, in check()).
# The ReplicaSets show what was rolled out; the check's own rollout shows that nobody notices (D40).
# shellcheck disable=SC2016
# shellcheck source=/dev/null
source /opt/devlab/lib/check.sh
# shellcheck source=/dev/null
source /opt/devlab/lib/k8s.sh
devlab_k8s_check_trap

export REPO=registry.localhost:5000/hello
DEPLOY=$(kubectl -n default get deployment hello -o json 2>/dev/null) || DEPLOY=null
# ReplicaSets of the Deployment hello: image, pods, every revision each has had.
SETS=$(kubectl -n default get replicasets -o json 2>/dev/null | jq '[.items[]
  | select(any(.metadata.ownerReferences[]?; .kind == "Deployment" and .name == "hello"))
  | { image: .spec.template.spec.containers[0].image, pods: .status.replicas,
      revisions: (((.metadata.annotations["deployment.kubernetes.io/revision-history"] // "") | split(","))
        + [.metadata.annotations["deployment.kubernetes.io/revision"]] | map(select(. != null and . != ""))) }]') || SETS='[]'
export DEPLOY SETS
ANSWER=$(sed -n 's/^[[:space:]]*bad-revision[[:space:]]*=//p' /home/learner/answers/rollout.txt 2>/dev/null |
  tail -n 1 | tr -d '[:space:]')
export ANSWER

check "the Deployment hello never runs fewer than 3 ready pods (maxUnavailable: 0, maxSurge: 1)" '
  jq -e ".spec.replicas == 3 and .spec.strategy.type == \"RollingUpdate\"
    and .spec.strategy.rollingUpdate.maxUnavailable == 0
    and .spec.strategy.rollingUpdate.maxSurge == 1" <<<"$DEPLOY"'
# complete: every pod is updated and ready, and no other pod of the Deployment is left.
complete() {
  kubectl -n default get deployment hello -o json | jq -e '.spec.template.spec.containers[0].image == "'"$REPO"':1.1"
    and .status.observedGeneration == .metadata.generation
    and .status.replicas == 3 and .status.updatedReplicas == 3 and .status.readyReplicas == 3'
}
export -f complete
retry "all 3 pods run version 1.1, and the rollout is complete" 20 'complete'
check "version 1.2 was rolled out once, and none of its pods is left" '
  jq -e --arg i "$REPO:1.2" "any(.[]; .image == \$i) and all(.[] | select(.image == \$i); .pods == 0)" <<<"$SETS"'
check "answers/rollout.txt in your home folder names the revision of 1.2 (bad-revision=…)" '
  test -n "$ANSWER" && jq -e --arg i "$REPO:1.2" --arg a "$ANSWER" \
    "any(.[] | select(.image == \$i); .revisions | index(\$a) != null)" <<<"$SETS"'
check "the pods still have their readiness probe on /health" \
  'jq -e ".spec.template.spec.containers[0].readinessProbe.httpGet.path == \"/health\"" <<<"$DEPLOY"'
check "k8s/hello.yaml in your home folder matches the cluster (kubectl diff -f ~/k8s/ shows nothing)" \
  'kubectl -n default diff -f /home/learner/k8s'
if complete >/dev/null 2>&1 && ! grep -qsF "$REPO:1.1" /home/learner/k8s/*.y*ml; then
  info "Your file k8s/hello.yaml doesn't say hello:1.1. kubectl rollout undo changes the cluster, not your file."
fi

# Replace all pods twice while another pod keeps asking (only when the rollout is complete).
if complete >/dev/null 2>&1; then
  CLIENT=$(devlab_k8s_client) && devlab_k8s_requests_start "$CLIENT" http://hello/
  RESULT=""
  if [ -n "$CLIENT" ] && devlab_k8s_roll hello 60; then
    RESULT=$(devlab_k8s_requests_stop "$CLIENT")
  fi
  export RESULT
  check "no request fails while all pods are replaced" \
    'read -r ok failed <<<"$RESULT" && test "${ok:-0}" -ge 30 && test "$failed" = 0'
  if [ -n "$RESULT" ]; then info "Requests during the check's own rollout: ${RESULT% *} answered, ${RESULT#* } failed."; fi
else
  check "no request fails while all pods are replaced (needs a complete rollout of 1.1 first)" 'false'
fi
finish
