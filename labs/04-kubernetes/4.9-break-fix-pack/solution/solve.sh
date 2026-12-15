#!/usr/bin/env bash
# Lab 4.9: the edits and commands a learner would use, as the learner.
set -euo pipefail
sudo -iu learner bash -euo pipefail <<'LEARNER'
cd ~/k8s
sed -i 's/cpu: "50"/cpu: 50m/' report.yaml
sed -i 's/hello:v1\.1/hello:1.1/' hello.yaml
sed -i 's/app: website/app: web/' web.yaml
kubectl apply -f report.yaml -f hello.yaml -f web.yaml
password=$(kubectl -n prod get secret shop-db -o jsonpath='{.data.DB_PASWORD}')
kubectl -n prod patch secret shop-db --type merge \
  -p "{\"data\":{\"DB_PASWORD\":null,\"DB_PASSWORD\":\"$password\"}}"
kubectl -n prod rollout restart deployment/shop
for app in shop hello web report; do
  kubectl -n prod rollout status "deployment/$app" --timeout=180s
done
cat >~/answers/notes.md <<'NOTES'
- shop: CrashLoopBackOff, the log said that the password login failed. The key in the Secret shop-db
  was DB_PASWORD. Renamed it to DB_PASSWORD and restarted the Deployment.
- hello: ImagePullBackOff, the tag v1.1 doesn't exist. Now 1.1.
- web: no endpoints, the Service selected app=website. Now app=web.
- report: Pending, it asked for 50 CPUs. Now 50m.
NOTES
LEARNER
