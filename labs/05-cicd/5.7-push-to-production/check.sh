#!/usr/bin/env bash
# Lab 5.7 check. Commands are single-quoted on purpose (they run later, in check()).
# Two commits of the check decide (D48): a good one has to be live within five minutes, one with a
# failing test must not get there. Both are taken back.
# shellcheck disable=SC2016
# shellcheck source=/dev/null
source /opt/devlab/lib/check.sh
# shellcheck source=/dev/null
source /opt/devlab/lib/hello-repo.sh
devlab_hello_check_trap

IMAGE=ci:3000/acme/hello
# live <commit>: production asks for this commit's image, and three requests in a row reach it.
live() {
  [ "$(devlab_hello_running production)" = "$IMAGE:$1" ] || return 1
  for _ in 1 2 3; do
    curl -fs -m 3 -H "Host: production" http://127.0.0.1/ | grep -q -- "$1" || return 1
  done
}
export -f devlab_hello_running live
export IMAGE

devlab_hello_clone
REPO=$DEVLAB_CHECK_DIR/hello
HEAD_SHA=$(git -C "$REPO" rev-parse HEAD)
# A run that is still busy with the learner's last push may finish first.
HEAD_RUN=$(devlab_hello_run "$HEAD_SHA" 120 push)
export HEAD_SHA HEAD_RUN
check "the newest commit on main has a green run" 'test "$HEAD_RUN" = success'
retry "the newest commit on main is live at http://production/" "$([ "$HEAD_RUN" = success ] && echo 15 || echo 1)" \
  'live "$HEAD_SHA"'
check "the live app is healthy: /health answers {\"status\":\"UP\"}" \
  'live "$HEAD_SHA" && test "$(curl -fs -m 3 -H "Host: production" http://127.0.0.1/health)" = "{\"status\":\"UP\"}"'
if [ "$HEAD_RUN" = none ]; then
  info "No run started for your last push to main. A pipeline that doesn't start has nothing to say: look at when it wants to run."
fi

LIVE=no
if [ "$HEAD_RUN" = success ]; then
  echo "A line from the check." >>"$REPO/README.md"
  BEGIN=$SECONDS
  devlab_hello_main_push "good" 300
  while [ $((SECONDS - BEGIN)) -lt 300 ] && [ "$MAIN_RUN" = success ]; do
    if live "$MAIN_SHA"; then
      LIVE=yes
      info "The check's commit was live $((SECONDS - BEGIN)) seconds after the push."
      break
    fi
    # The run is over: what isn't live a moment later never will be.
    [ $((SECONDS - BEGIN)) -lt 60 ] || break
    sleep 1
  done
  GOOD_SHA=$MAIN_SHA
fi
export LIVE GOOD_SHA
check "a new commit is live within five minutes of the push" 'test "$LIVE" = yes'

if [ "$LIVE" = yes ]; then
  cat >"$REPO/devlab_check_test.go" <<'GO'
package main

import "testing"

func TestDevlabCheck(t *testing.T) { t.Fatal("devlab: this test fails on purpose") }
GO
  devlab_hello_main_push "failing test" 180
  export BAD_RUN=$MAIN_RUN
  check "a commit with a failing test makes the run red" 'test "$BAD_RUN" = failure'
  check "and production stays as it was" 'live "$GOOD_SHA"'
else
  check "a commit with a failing test makes the run red (needs a working pipeline first)" 'false'
  check "and production stays as it was (needs a working pipeline first)" 'false'
fi

if [ ! -s /home/learner/answers/notes.md ]; then
  info "There are no notes in ~/answers/notes.md yet. What you saw, the cause, the fix: the next person will thank you."
fi
finish
