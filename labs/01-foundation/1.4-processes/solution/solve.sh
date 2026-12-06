#!/usr/bin/env bash
set -euo pipefail

A=/home/learner/answers
pgrep -xo cruncher > "$A/cruncher.pid"
kill "$(cat "$A/cruncher.pid")"
lsof -t /var/tmp/locked.dat | head -n 1 > "$A/holder.pid"
chown learner:learner "$A"/*.pid
