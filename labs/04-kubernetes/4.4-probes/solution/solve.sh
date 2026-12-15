#!/usr/bin/env bash
# Lab 4.4: the edit and the commands a learner would use, as the learner.
set -euo pipefail
sudo -iu learner bash -euo pipefail <<'LEARNER'
cat >/tmp/probes.yaml <<'YAML'
          startupProbe:
            httpGet:
              path: /actuator/health/liveness
              port: 8080
            periodSeconds: 2
            failureThreshold: 45
            timeoutSeconds: 3
          readinessProbe:
            httpGet:
              path: /actuator/health/readiness
              port: 8080
            periodSeconds: 3
            failureThreshold: 2
            timeoutSeconds: 3
          livenessProbe:
            httpGet:
              path: /actuator/health/liveness
              port: 8080
            periodSeconds: 10
            failureThreshold: 3
            timeoutSeconds: 3
YAML
sed -i '/- containerPort: 8080/r /tmp/probes.yaml' ~/k8s/shop.yaml
rm /tmp/probes.yaml
kubectl apply -f ~/k8s/shop.yaml
kubectl rollout status deployment/shop --timeout=180s
LEARNER
