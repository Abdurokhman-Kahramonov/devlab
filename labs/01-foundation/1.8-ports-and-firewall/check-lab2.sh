#!/usr/bin/env bash
# Lab 1.8 check on lab2: what the rest of the network sees.
# shellcheck source=/dev/null
source /opt/devlab/lib/check.sh

check "from lab2: inventory on lab1:8081 answers" 'curl -fs -m 5 http://lab1:8081/'
check "from lab2: lab1:9090 is blocked" '! curl -s -m 5 -o /dev/null http://lab1:9090/'
finish
