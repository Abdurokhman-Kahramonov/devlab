#!/usr/bin/env bash
# Lab 4.6 (k8s): shop with one pod and probes, but without a CPU request, and a k6 load test in
# ~/k8s/load/. ~/practice/demo.yaml is for the tutorial. Safe to run more than once.
set -euo pipefail
# shellcheck source=/dev/null
source /opt/devlab/lib/k8s.sh

devlab_k8s_reset
devlab_k8s_learner_files k8s shop.yaml
devlab_k8s_learner_files k8s/load load.yaml
devlab_k8s_learner_files practice demo.yaml
kubectl apply -f /home/learner/k8s/ >/dev/null
echo "Waiting for the shop to start..."
kubectl rollout status deployment/shop --timeout=180s >/dev/null

echo "Lab ready: one shop pod from ~/k8s/shop.yaml, a load test in ~/k8s/load/."
