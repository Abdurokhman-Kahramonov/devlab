#!/usr/bin/env bash
# Lab 4.5: the files and commands a learner would use, as the learner.
set -euo pipefail
sudo -iu learner bash -euo pipefail <<'LEARNER'
cd ~/k8s
password=$(sed -n '/name: DB_PASSWORD/{n;s/^ *value: //p}' shop.yaml)
kubectl create configmap shop-config --from-literal=LOG_FORMAT=plain \
  --from-literal=DB_URL=jdbc:postgresql://postgres:5432/shop --dry-run=client -o yaml >config.yaml
kubectl create secret generic shop-db --from-literal=username=shop --from-literal=password="$password"

# ref <file> <variable> <kind> <name> <key>: "value: …" of that variable becomes a reference.
ref() {
  sed -i "/- name: $2\$/{n;s/.*/              valueFrom:\n                $3:\n                  name: $4\n                  key: $5/}" "$1"
}
sed -i 's/^            - name: DB_USER$/            - name: DB_URL\n              value: x\n&/' shop.yaml
ref shop.yaml DB_URL configMapKeyRef shop-config DB_URL
ref shop.yaml LOG_FORMAT configMapKeyRef shop-config LOG_FORMAT
ref shop.yaml DB_USER secretKeyRef shop-db username
ref shop.yaml DB_PASSWORD secretKeyRef shop-db password
ref postgres.yaml POSTGRES_USER secretKeyRef shop-db username
ref postgres.yaml POSTGRES_PASSWORD secretKeyRef shop-db password
kubectl apply -f ~/k8s/
kubectl rollout status statefulset/postgres --timeout=120s
kubectl rollout status deployment/shop --timeout=240s
LEARNER
