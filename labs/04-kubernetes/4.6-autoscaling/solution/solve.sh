#!/usr/bin/env bash
# Lab 4.6: the files and commands a learner would use, as the learner.
set -euo pipefail
sudo -iu learner bash -euo pipefail <<'LEARNER'
f=~/k8s/shop.yaml
sed -i '/^  replicas: 1$/d' "$f"
sed -i 's/^            requests:$/&\n              cpu: 250m/; s/^            limits:$/&\n              cpu: "1"/' "$f"
kubectl autoscale deployment shop --min=1 --max=4 --cpu=60% --dry-run=client -o yaml |
  sed 's/^  minReplicas: 1$/&\n  behavior:\n    scaleDown:\n      stabilizationWindowSeconds: 30/' >~/k8s/hpa.yaml
kubectl apply -f ~/k8s/
kubectl rollout status deployment/shop --timeout=180s
LEARNER
