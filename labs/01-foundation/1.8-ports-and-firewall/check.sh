#!/usr/bin/env bash
# Lab 1.8 check on lab1. Commands are single-quoted on purpose (they run later, in check()).
# shellcheck disable=SC2016,SC2088
# shellcheck source=/dev/null
source /opt/devlab/lib/check.sh

check "~/answers/port-9090.txt names the process on port 9090" \
  'test "$(head -n 1 /home/learner/answers/port-9090.txt | tr -d "[:space:]")" = legacy-agent'
check "the process on port 9090 is still running" 'ss -ltn | grep -q ":9090 "'
check "ufw is active" 'ufw status | grep -q "^Status: active"'
check "ufw allows SSH (22/tcp)" 'ufw status | grep -Eq "^(22(/tcp)?|OpenSSH)( on [^ ]+)? +(ALLOW|LIMIT)"'
check "ufw allows 8081/tcp" 'ufw status | grep -Eq "^8081(/tcp)?( on [^ ]+)? +ALLOW"'
check "ufw denies other incoming traffic by default" \
  'ufw status verbose | grep -Eq "^Default: (deny|reject) \(incoming\)"'
check "ufw does not allow 9090" '! ufw status | grep -Eq "^9090(/tcp)?( on [^ ]+)? +(ALLOW|LIMIT)"'
finish
