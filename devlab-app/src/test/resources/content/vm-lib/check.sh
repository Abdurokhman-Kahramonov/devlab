#!/usr/bin/env bash
# devlab check helpers, installed at /opt/devlab/lib/check.sh in every VM (project.md 6.3).
# A lab's check.sh sources this file, calls check/retry/info once per requirement, then finish.
# Output protocol: one line per requirement, "PASS <msg>", "FAIL <msg>" or "INFO <msg>".

DEVLAB_FAILED=0

# check "<message>" '<bash command>'
check() {
  if bash -c "$2" &>/dev/null; then
    echo "PASS $1"
  else
    echo "FAIL $1"
    DEVLAB_FAILED=1
  fi
}

# retry "<message>" <seconds> '<bash command>'  — for things that take time (service restarts)
retry() {
  local msg="$1" secs="$2" cmd="$3"
  for _ in $(seq "$secs"); do
    if bash -c "$cmd" &>/dev/null; then
      echo "PASS $msg"
      return
    fi
    sleep 1
  done
  echo "FAIL $msg"
  DEVLAB_FAILED=1
}

info() { echo "INFO $*"; }

finish() { exit "$DEVLAB_FAILED"; }
