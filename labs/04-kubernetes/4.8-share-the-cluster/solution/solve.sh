#!/usr/bin/env bash
# Lab 4.8: the files and commands a learner would use, as the learner.
set -euo pipefail
sudo -iu learner bash -euo pipefail <<'LEARNER'
kubectl create namespace team-a
kubectl create namespace team-b
kubectl create quota team-b -n team-b --hard=pods=5,requests.cpu=500m,requests.memory=512Mi
cat >~/k8s/defaults.yaml <<'YAML'
apiVersion: v1
kind: LimitRange
metadata:
  name: defaults
  namespace: team-b
spec:
  limits:
    - type: Container
      defaultRequest:
        cpu: 50m
        memory: 32Mi
      default:
        cpu: 200m
        memory: 64Mi
YAML
kubectl apply -f ~/k8s/defaults.yaml
kubectl apply -n team-a -f ~/k8s/hello.yaml
kubectl apply -n team-b -f ~/k8s/report.yaml
kubectl rollout status -n team-a deployment/hello --timeout=90s
kubectl rollout status -n team-b deployment/report --timeout=90s
kubectl delete -n default -f ~/k8s/hello.yaml -f ~/k8s/report.yaml
kubectl create poddisruptionbudget hello -n team-a --selector=app=hello --max-unavailable=1
kubectl drain k3d-devlab-agent-1 --ignore-daemonsets --delete-emptydir-data --timeout=120s
kubectl rollout status -n team-a deployment/hello --timeout=90s
LEARNER
