#!/usr/bin/env bash
# Lab 4.7: the files and commands a learner would use, as the learner.
set -euo pipefail
sudo -iu learner bash -euo pipefail <<'LEARNER'
kubectl create ingress shop --class=traefik --rule='shop.lab.internal/*=shop:80' \
  --dry-run=client -o yaml >~/k8s/ingress.yaml
cat >~/k8s/route.yaml <<'YAML'
apiVersion: gateway.networking.k8s.io/v1
kind: HTTPRoute
metadata:
  name: hello
spec:
  parentRefs:
    - name: traefik-gateway
      namespace: kube-system
  hostnames:
    - hello.lab.internal
  rules:
    - matches:
        - headers:
            - name: X-Canary
              value: "true"
      backendRefs:
        - name: hello-next
          port: 80
    - backendRefs:
        - name: hello
          port: 80
          weight: 90
        - name: hello-next
          port: 80
          weight: 10
YAML
kubectl apply -f ~/k8s/
LEARNER
