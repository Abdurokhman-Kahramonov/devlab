#!/usr/bin/env bash
# Lab 4.3 (k8s): hello 1.0 (3 replicas, readiness probe) running from ~/k8s/hello.yaml. 1.1 is good;
# 1.2 listens on the wrong port, so it never gets ready. ~/practice/demo.yaml is for the tutorial.
# Safe to run more than once.
set -euo pipefail
# shellcheck source=/dev/null
source /opt/devlab/lib/k8s.sh

devlab_k8s_reset
devlab_k8s_learner_files k8s hello.yaml
devlab_k8s_learner_files practice demo.yaml
kubectl apply -f /home/learner/k8s/ >/dev/null
kubectl rollout status deployment/hello --timeout=120s >/dev/null

echo "Lab ready: hello 1.0 runs from ~/k8s/hello.yaml."
