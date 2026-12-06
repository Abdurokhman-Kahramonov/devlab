#!/usr/bin/env bash
# Lab 1.1 check. Commands are single-quoted on purpose (they run later, in check());
# "~" in messages is display text.
# shellcheck disable=SC2016,SC2088
# shellcheck source=/dev/null
source /opt/devlab/lib/check.sh

SECRET=/var/lib/devlab/1.1-shell-basics
export W=/home/learner/projects/webapp
REPORT=$(cat "$SECRET/report-path" 2>/dev/null)
BIG=$(cat "$SECRET/big-path" 2>/dev/null)
export REPORT BIG

check "~/projects/webapp has src, tests and docs" \
  'test -d "$W/src" && test -d "$W/tests" && test -d "$W/docs"'
check "README.md starts with the line '# webapp'" \
  'test "$(head -n 1 "$W/README.md")" = "# webapp"'
check "docs/report-2026.csv is an exact copy of the report" \
  'test ! -L "$W/docs/report-2026.csv" && cmp -s "$REPORT" "$W/docs/report-2026.csv"'
check "~/answers/big-file.txt has the path of the big file" \
  'test "$(head -n 1 /home/learner/answers/big-file.txt | tr -d "[:space:]")" = "$BIG"'
check "everything under ~/projects belongs to learner" \
  'test -d /home/learner/projects && test -z "$(find /home/learner/projects ! -user learner)"'
finish
