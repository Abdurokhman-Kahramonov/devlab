#!/usr/bin/env bash
# Runs on lab1 first: start the capture in the background, write the answer.
# solve-lab2.sh then makes the request.
set -euo pipefail

rm -f /tmp/capture.pcap
setsid -f timeout 120 tcpdump -i any -U -w /tmp/capture.pcap -c 40 'tcp port 8000' \
  </dev/null >/dev/null 2>&1
for _ in $(seq 20); do
  test -s /tmp/capture.pcap && break
  sleep 0.5
done
sleep 1
getent hosts lab2 | awk '{print $1; exit}' > /home/learner/answers/lab2-ip.txt
chown learner:learner /home/learner/answers/lab2-ip.txt
