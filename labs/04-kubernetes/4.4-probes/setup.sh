#!/usr/bin/env bash
# Lab 4.4 (k8s): shop with two replicas and a Service, without probes, running from
# ~/k8s/shop.yaml. ~/practice/demo.yaml is for the tutorial. Safe to run more than once.
set -euo pipefail
# shellcheck source=/dev/null
source /opt/devlab/lib/k8s.sh

devlab_k8s_reset
devlab_k8s_learner_files k8s shop.yaml
devlab_k8s_learner_files practice demo.yaml
kubectl apply -f /home/learner/k8s/ >/dev/null
kubectl rollout status deployment/shop --timeout=180s >/dev/null
# "Ready" says nothing without a probe, so ask the app itself.
echo "Waiting for the shop to start..."
devlab_k8s_answers default shop 8080 /actuator/health/readiness 180

echo "Lab ready: two shop pods run from ~/k8s/shop.yaml, without any probe."
