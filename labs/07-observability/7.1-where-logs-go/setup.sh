#!/usr/bin/env bash
# Lab 7.1 (k8s): a failed service, a stopped container and a pod that restarts every minute, each with
# its reason in its own log. Docker and the journal have no limits of their own. The answers differ in
# every attempt. Safe to run more than once.
set -euo pipefail
# shellcheck source=/dev/null
source /opt/devlab/lib/k8s.sh

STATE=/var/lib/devlab/7.1-where-logs-go
install -d -m 700 "$STATE"

# Docker as it was installed: no settings, so no limit for logs. The learner may have broken it.
if [ -e /etc/docker/daemon.json ] || ! systemctl is-active --quiet docker ||
  [ -d /etc/systemd/system/docker.service.d ] || [ -d /run/systemd/system/docker.service.d ]; then
  rm -rf /etc/docker/daemon.json /{etc,run}/systemd/system/docker.service.d
  systemctl daemon-reload
  systemctl reset-failed docker 2>/dev/null || true
  systemctl restart docker
  rm -f "$DEVLAB_K8S_PRISTINE"
fi
docker rm -f price-feed talker limited >/dev/null 2>&1 || true
systemctl stop talker 2>/dev/null || true
systemctl reset-failed talker 2>/dev/null || true
devlab_k8s_reset

# The journal as Ubuntu sets it up.
rm -rf /{etc,run}/systemd/journald.conf.d
if grep -qE '^[[:space:]]*[A-Z]' /etc/systemd/journald.conf; then
  printf '[Journal]\n#SystemMaxUse=\n' >/etc/systemd/journald.conf
fi
systemctl restart systemd-journald

line=$((RANDOM % 60 + 21))
host="prices-$(shuf -n 1 -e eu us asia)$((RANDOM % 90 + 10)).acme.example"
setting=$(shuf -n 1 -e SMTP_USER SMTP_TOKEN MAIL_SENDER MAIL_DOMAIN RELAY_HOST REPLY_ADDRESS)
printf 'stock-sync=%s\nprice-feed=%s\nmailer=%s\n' "$line" "$host" "$setting" >"$STATE/expected"

# A service
install -d -m 755 /etc/stock-sync
for n in $(seq 90); do
  amount=$((RANDOM % 80 + 5))
  if [ "$n" = "$line" ]; then amount=twelve; fi
  echo "supplier-$n,tea,$amount"
done >/etc/stock-sync/suppliers.csv
chmod 600 /etc/stock-sync/suppliers.csv
install -m 755 files/stock-sync.sh /usr/local/bin/stock-sync
install -m 644 files/stock-sync.service /etc/systemd/system/stock-sync.service
systemctl daemon-reload
systemctl start stock-sync 2>/dev/null || true # it fails: that is the lab

# A container. Its image comes from the cluster's own registry, so nothing is downloaded; the tutorial
# uses it too.
docker pull -q localhost:5000/library/alpine:3.25 >/dev/null
docker tag localhost:5000/library/alpine:3.25 alpine:3.25
docker image rm localhost:5000/library/alpine:3.25 >/dev/null
docker run -d --name price-feed -e SOURCE="$host" alpine:3.25 sh -c "$(cat files/price-feed)" >/dev/null
docker wait price-feed >/dev/null

# A pod
kubectl apply -f files/mailer.yaml >/dev/null
kubectl -n mail create configmap mailer-app --from-file=mailer.sh=files/mailer --dry-run=client -o yaml | kubectl apply -f - >/dev/null
kubectl -n mail create configmap mailer --from-literal=MISSING="$setting" --dry-run=client -o yaml | kubectl apply -f - >/dev/null
echo "Waiting for the mailer's first restart (about a minute)..."
for _ in $(seq 100); do
  restarts=$(kubectl -n mail get pods -l app=mailer -o jsonpath='{.items[0].status.containerStatuses[0].restartCount}' 2>/dev/null || true)
  if [ "${restarts:-0}" -ge 1 ]; then break; fi
  sleep 2
done
[ "${restarts:-0}" -ge 1 ] || { echo "The mailer didn't start in time. Click Reset to try again." >&2; exit 1; }

install -d -o learner -g learner -m 755 /home/learner/practice
install -o learner -g learner -m 644 files/talker.yaml /home/learner/practice/

echo "Lab ready: stock-sync, price-feed and mailer had a bad night."
