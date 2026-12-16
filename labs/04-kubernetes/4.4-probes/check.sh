#!/usr/bin/env bash
# Lab 4.4 check. Commands are single-quoted on purpose (they run later, in check()).
# The probes are read from the API, then proven: a restart under load and a frozen JVM (D40).
# shellcheck disable=SC2016
# shellcheck source=/dev/null
source /opt/devlab/lib/check.sh
# shellcheck source=/dev/null
source /opt/devlab/lib/k8s.sh
devlab_k8s_check_trap
FROZEN=""
# A frozen process must not survive this check, whatever happens.
thaw() { if [ -n "$FROZEN" ]; then kill -CONT "$FROZEN" 2>/dev/null; fi; }
trap 'thaw; devlab_k8s_check_cleanup' EXIT

DEPLOY=$(kubectl -n default get deployment shop -o json 2>/dev/null) || DEPLOY=null
CONTAINER=$(jq '.spec.template.spec.containers[0] // {}' <<<"$DEPLOY")
export DEPLOY CONTAINER
# The API fills in the defaults (period 10, threshold 3), so both numbers are always there.
check "startup probe: asks the shop for at least 60 seconds before giving up" '
  jq -e ".startupProbe | (.httpGet.path // \"\" | startswith(\"/actuator/health\"))
    and .periodSeconds * .failureThreshold + (.initialDelaySeconds // 0) >= 60" <<<"$CONTAINER"'
check "readiness probe: asks /actuator/health/readiness" \
  'jq -e ".readinessProbe.httpGet.path == \"/actuator/health/readiness\"" <<<"$CONTAINER"'
check "liveness probe: asks /actuator/health/liveness" \
  'jq -e ".livenessProbe.httpGet.path == \"/actuator/health/liveness\"" <<<"$CONTAINER"'
case "$(jq -r '.livenessProbe.httpGet.path // ""' <<<"$CONTAINER")" in
/actuator/health | /actuator/health/ | /actuator/health/readiness)
  info "This liveness probe depends on the database. If the database is away for a minute, Kubernetes restarts every shop pod, and that repairs nothing."
  ;;
esac
check "liveness probe: needs more than one failure, and reacts within 60 seconds" '
  jq -e ".livenessProbe | .failureThreshold >= 2 and .periodSeconds * .failureThreshold <= 60" <<<"$CONTAINER"'

# complete: both pods are of the newest version and ready.
complete() {
  kubectl -n default get deployment shop -o json | jq -e '.status.observedGeneration == .metadata.generation
    and .spec.replicas == 2 and .status.replicas == 2 and .status.updatedReplicas == 2
    and .status.readyReplicas == 2'
}
export -f complete
retry "both shop pods are ready" 90 'complete'

SLOW=no
if complete >/dev/null 2>&1 &&
  jq -e '.startupProbe or .readinessProbe' <<<"$CONTAINER" >/dev/null; then
  RESULT=""
  if CLIENT=$(devlab_k8s_client) &&
    devlab_k8s_requests_start "$CLIENT" http://shop/api/products &&
    kubectl -n default rollout restart deployment/shop >/dev/null 2>&1; then
    if kubectl -n default rollout status deployment/shop --timeout=200s >/dev/null 2>&1; then
      RESULT=$(devlab_k8s_requests_stop "$CLIENT")
    else
      SLOW=yes
    fi
  fi
  export RESULT
  check "no request fails while all shop pods are restarted" \
    'read -r ok failed <<<"$RESULT" && test "${ok:-0}" -ge 30 && test "$failed" = 0'
  if [ "$SLOW" = yes ]; then
    info "The restart wasn't finished after 200 seconds. Does a probe wait too long before it asks for the first time (initialDelaySeconds)?"
  fi
  if [ -n "$RESULT" ]; then info "Requests during the restart: ${RESULT% *} answered, ${RESULT#* } failed."; fi
else
  check "no request fails while all shop pods are restarted (needs two ready pods with a readiness probe first)" 'false'
fi

# Freeze one JVM (SIGSTOP from the VM, which sees the processes of all pods) and watch.
POD=$(kubectl -n default get pods -l app=shop -o json 2>/dev/null | jq -r '[.items[]
  | select(.metadata.deletionTimestamp == null) | .metadata.name][0] // empty')
export POD
restarts() { kubectl -n default get pod "$POD" -o jsonpath='{.status.containerStatuses[0].restartCount}'; }
export -f restarts
if complete >/dev/null 2>&1 && [ -n "$POD" ] &&
  jq -e '.livenessProbe and .readinessProbe' <<<"$CONTAINER" >/dev/null; then
  BEFORE=$(restarts)
  export BEFORE
  FROZEN=$(devlab_k8s_pod_pid "$POD" java) && kill -STOP "$FROZEN"
  retry "a frozen shop process: its pod is not ready, so it gets no traffic" 60 \
    'kubectl -n default wait --for=condition=Ready=false "pod/$POD" --timeout=1s'
  retry "a frozen shop process: the container is restarted" 120 'test "$(restarts)" -gt "$BEFORE"'
  retry "a frozen shop process: the pod is ready again after the restart" 100 \
    'test "$(restarts)" -gt "$BEFORE" && complete'
else
  check "a frozen shop process is restarted (needs two ready pods with readiness and liveness probes first)" 'false'
fi
finish
