#!/usr/bin/env bash
# Runs on lab2 after solve.sh: the request that lab1 is recording.
set -euo pipefail

curl -fsS http://lab1:8000/hello.txt
sleep 2
