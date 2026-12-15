#!/usr/bin/env bash
# Lab 4.8 (k8s): hello (3 pods) and report, both in the namespace default, from ~/k8s/.
# ~/practice/demo.yaml is for the tutorial. Safe to run more than once.
set -euo pipefail
# shellcheck source=/dev/null
source /opt/devlab/lib/k8s.sh

devlab_k8s_reset
devlab_k8s_learner_files k8s hello.yaml report.yaml
devlab_k8s_learner_files practice demo.yaml
kubectl apply -f /home/learner/k8s/ >/dev/null
kubectl rollout status deployment/hello --timeout=120s >/dev/null
kubectl rollout status deployment/report --timeout=120s >/dev/null

echo "Lab ready: hello and report run side by side in the namespace default."
