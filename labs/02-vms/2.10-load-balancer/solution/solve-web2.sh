#!/usr/bin/env bash
# Lab 2.10 solution on web2: start go-hello now and at every boot.
set -euo pipefail
systemctl enable --now go-hello.service
for _ in $(seq 30); do
  curl -fs -m 2 http://127.0.0.1:8080/health >/dev/null && exit 0
  sleep 1
done
echo "go-hello does not answer on web2." >&2
exit 1
