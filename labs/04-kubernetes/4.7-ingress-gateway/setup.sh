#!/usr/bin/env bash
# Lab 4.7 (k8s): shop, hello 1.0 and hello-next 1.1 with Services, no route from outside. Traefik
# and its Gateway kube-system/traefik-gateway are part of the cluster (D39).
# Safe to run more than once.
set -euo pipefail
# shellcheck source=/dev/null
source /opt/devlab/lib/k8s.sh

devlab_k8s_reset
devlab_k8s_learner_files k8s apps.yaml
devlab_k8s_learner_files practice demo.yaml demo-route.yaml
kubectl apply -f /home/learner/k8s/ >/dev/null
echo "Waiting for the apps to start..."
for app in hello hello-next shop; do
  kubectl rollout status "deployment/$app" --timeout=180s >/dev/null
done

echo "Lab ready: shop, hello and hello-next run; nothing is reachable from outside yet."
