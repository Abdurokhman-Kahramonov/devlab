#!/usr/bin/env bash
# Lab 7.1 solution, as root.
set -euo pipefail
export KUBECONFIG=/root/.kube/config
line=$(journalctl -u stock-sync --no-pager | sed -n 's/.*suppliers.csv, line \([0-9]*\):.*/\1/p' | tail -n 1)
host=$(docker logs price-feed 2>&1 | sed -n 's/^ERROR: cannot reach \([^:]*\):.*/\1/p')
# Between two runs (Error, CrashLoopBackOff) the reason is in the log without --previous.
setting=
for _ in $(seq 60); do
  setting=$( (kubectl -n mail logs deploy/mailer --previous || true; kubectl -n mail logs deploy/mailer || true) 2>/dev/null |
    sed -n 's/^FATAL: the setting \([A-Z_]*\) .*/\1/p' | tail -n 1)
  if [ -n "$setting" ]; then break; fi
  sleep 2
done
[ -n "$line" ] && [ -n "$host" ] && [ -n "$setting" ]
printf 'stock-sync=%s\nprice-feed=%s\nmailer=%s\n' "$line" "$host" "$setting" >/home/learner/answers/reasons.txt

mkdir -p /etc/systemd/journald.conf.d
printf '[Journal]\nSystemMaxUse=500M\n' >/etc/systemd/journald.conf.d/limit.conf
systemctl restart systemd-journald

echo '{ "log-opts": { "max-size": "10m", "max-file": "3" } }' >/etc/docker/daemon.json
systemctl restart docker
