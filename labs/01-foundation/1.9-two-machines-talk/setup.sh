#!/usr/bin/env bash
# Lab 1.9 (lab1): a web server on :8000 serving hello.txt. Safe to run more than once.
set -euo pipefail

if ! command -v tcpdump >/dev/null; then
  apt-get update -q -o DPkg::Lock::Timeout=300
  DEBIAN_FRONTEND=noninteractive apt-get install -y -q -o DPkg::Lock::Timeout=300 tcpdump
fi
mkdir -p /srv/www
echo "hello from lab1" > /srv/www/hello.txt
install -m 644 files/hello-web.service /etc/systemd/system/
systemctl daemon-reload
systemctl enable --now hello-web.service
systemctl restart hello-web.service
rm -f /tmp/capture.pcap
rm -rf /home/learner/answers
install -d -o learner -g learner -m 755 /home/learner/answers

for _ in $(seq 30); do
  if curl -fs -o /dev/null http://localhost:8000/hello.txt; then
    echo "Lab ready: lab1 serves http://lab1:8000/hello.txt"
    exit 0
  fi
  sleep 1
done
echo "The web server did not start." >&2
exit 1
