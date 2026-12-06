#!/usr/bin/env bash
# Lab 1.4 check. Commands are single-quoted on purpose (they run later, in check()).
# shellcheck disable=SC2016,SC2088
# shellcheck source=/dev/null
source /opt/devlab/lib/check.sh

SECRET=/var/lib/devlab/1.4-processes
CRUNCHER=$(cat "$SECRET/cruncher.pid" 2>/dev/null)
HOLDER=$(cat "$SECRET/holder.pid" 2>/dev/null)
export CRUNCHER HOLDER

answer() { head -n 1 "/home/learner/answers/$1" 2>/dev/null | tr -dc '0-9'; }
export -f answer

check "~/answers/cruncher.pid has the PID of the CPU hog" \
  'test -n "$CRUNCHER" && test "$(answer cruncher.pid)" = "$CRUNCHER"'
check "the CPU hog is stopped" '! pgrep -x cruncher'
check "~/answers/holder.pid has the PID of the process holding /var/tmp/locked.dat" \
  'test -n "$HOLDER" && test "$(answer holder.pid)" = "$HOLDER"'
check "that process is still running" 'test -n "$HOLDER" && kill -0 "$HOLDER"'
finish
