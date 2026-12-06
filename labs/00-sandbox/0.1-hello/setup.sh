#!/usr/bin/env bash
# Start from a clean state: no hello.txt. Safe to run more than once.
set -euo pipefail

rm -f /home/learner/hello.txt
echo "Sandbox ready."
