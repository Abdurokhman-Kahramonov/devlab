#!/usr/bin/env bash
# Lab 4.3: the edits and commands a learner would use, as the learner.
set -euo pipefail
sudo -iu learner bash -euo pipefail <<'LEARNER'
f=~/k8s/hello.yaml
sed -i 's/^  replicas: 3$/  replicas: 3\n  strategy:\n    type: RollingUpdate\n    rollingUpdate:\n      maxUnavailable: 0\n      maxSurge: 1/' "$f"
sed -i 's/hello:1\.0$/hello:1.1/' "$f"
kubectl apply -f ~/k8s/
kubectl rollout status deployment/hello --timeout=90s
sed -i 's/hello:1\.1$/hello:1.2/' "$f"
kubectl apply -f ~/k8s/
if kubectl rollout status deployment/hello --timeout=20s; then
  echo "1.2 was not supposed to work" >&2
  exit 1
fi
revision=$(kubectl get deployment hello -o jsonpath='{.metadata.annotations.deployment\.kubernetes\.io/revision}')
echo "bad-revision=$revision" >~/answers/rollout.txt
kubectl rollout undo deployment/hello
kubectl rollout status deployment/hello --timeout=90s
sed -i 's/hello:1\.2$/hello:1.1/' "$f"
kubectl apply -f ~/k8s/
LEARNER
