#!/usr/bin/env bash
# Lab 4.6 check. Commands are single-quoted on purpose (they run later, in check()).
# The HPA is read from the API, then proven with a k6 Job of the check's own (D40).
# shellcheck disable=SC2016
# shellcheck source=/dev/null
source /opt/devlab/lib/check.sh
# shellcheck source=/dev/null
source /opt/devlab/lib/k8s.sh
devlab_k8s_check_trap

DEPLOY=$(kubectl -n default get deployment shop -o json 2>/dev/null) || DEPLOY=null
HPA=$(kubectl -n default get hpa.v2.autoscaling shop -o json 2>/dev/null) || HPA=null
export DEPLOY HPA
hpa() { kubectl -n default get hpa.v2.autoscaling shop -o json; }
ready() { kubectl -n default get deployment shop -o jsonpath='{.status.readyReplicas}'; }
export -f hpa ready

check "the shop's container requests 250m CPU and has a CPU limit of 1" '
  jq -e ".spec.template.spec.containers[0].resources
    | .requests.cpu == \"250m\" and .limits.cpu == \"1\"" <<<"$DEPLOY"'
check "the HPA shop scales the Deployment shop between 1 and 4 pods" '
  jq -e ".spec | .scaleTargetRef.kind == \"Deployment\" and .scaleTargetRef.name == \"shop\"
    and .minReplicas == 1 and .maxReplicas == 4" <<<"$HPA"'
check "its target is 60 % CPU utilization" '
  jq -e "any(.spec.metrics[]; .type == \"Resource\" and .resource.name == \"cpu\"
    and .resource.target.averageUtilization == 60)" <<<"$HPA"'
check "it waits 30 seconds before it removes pods" \
  'jq -e ".spec.behavior.scaleDown.stabilizationWindowSeconds == 30" <<<"$HPA"'
if jq -e '(.metadata.annotations["kubectl.kubernetes.io/last-applied-configuration"] // "{}")
  | fromjson | .spec.replicas' <<<"$DEPLOY" >/dev/null 2>&1; then
  info "The applied shop.yaml still has a line replicas: …. Each kubectl apply would set the number back, against the HPA."
fi

if [ "$HPA" = null ]; then
  check "the HPA sees the CPU use of the pods (there is no HPA shop yet)" 'false'
else
  retry "the HPA sees the CPU use of the pods (not <unknown>)" 90 \
    'hpa | jq -e "any(.status.currentMetrics[]?; .resource.current.averageUtilization != null)"'
fi
SEES=no
if hpa 2>/dev/null | jq -e 'any(.status.currentMetrics[]?; .resource.current.averageUtilization != null)' >/dev/null; then
  SEES=yes
fi

if [ "$SEES" = yes ]; then
  if [ "$(kubectl -n default get job load -o jsonpath='{.status.active}' 2>/dev/null)" = 1 ]; then
    info "Your own load test is still running; the check waits for it."
    kubectl -n default wait --for=condition=Complete job/load --timeout=130s >/dev/null 2>&1
  fi
  retry "without load, the shop runs with 1 pod" 150 \
    'test "$(hpa | jq -r .status.desiredReplicas)" = 1 && test "$(ready)" = 1'
else
  check "without load, the shop runs with 1 pod (needs a working HPA first)" 'false'
fi

if [ "$SEES" = yes ] && [ "$(ready)" = 1 ]; then
  # The same load as the learner's test, whatever is in that file now.
  NAME=$(devlab_check_name load)
  export NAME
  sed "s/name: load\$/name: $NAME/" files/load.yaml >"/tmp/$NAME.yaml"
  kubectl -n default create -f "/tmp/$NAME.yaml" >/dev/null 2>&1
  kubectl -n default label "job/$NAME" "configmap/$NAME" "$DEVLAB_K8S_CHECK_LABEL=1" >/dev/null 2>&1
  rm -f "/tmp/$NAME.yaml"
  retry "under load, the HPA asks for more than 1 pod" 110 \
    'test "$(hpa | jq -r .status.desiredReplicas)" -gt 1'
  retry "a second shop pod becomes ready" 90 'test "$(ready)" -ge 2'
  if [ "$(ready)" -ge 2 ] 2>/dev/null; then
    info "$(hpa | jq -r '"The HPA now asks for \(.status.desiredReplicas) pods. They go away again about a minute after the load."')"
  fi
else
  check "under load, the HPA starts a second pod that becomes ready (needs a working HPA first)" 'false'
fi
finish
