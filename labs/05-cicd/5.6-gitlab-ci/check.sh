#!/usr/bin/env bash
# Lab 5.6 check. Commands are single-quoted on purpose (they run later, in check()).
# The pipeline is judged by what it does with three commits of the check (D48): a good one on main,
# a merge request, and one with a failing test. All of it is taken back.
# shellcheck disable=SC2016
# shellcheck source=/dev/null
source /opt/devlab/lib/check.sh
# shellcheck source=/dev/null
source /opt/devlab/lib/gitlab.sh
devlab_gitlab_wait 120 >/dev/null 2>&1
devlab_gitlab_check_begin

REPO=$DEVLAB_CHECK_DIR/hello
# Reads a list of jobs: all of them, and those in the stage that deploys.
all() { jq -e "length > 0 and all(.[]; $2)" <<<"$1"; }
any() { jq -e "any(.[]; $2)" <<<"$1"; }
export -f all any
# The job whose artifact is the program.
builder() { jq -r '[.[] | select(.files and .stage == "build")][0].id // empty' <<<"$1"; }

HEAD_SHA=$(git -C "$REPO" rev-parse HEAD)
HEAD_JOBS=$(devlab_gitlab_jobs "$HEAD_SHA" 120)
HEAD_FILE=""
JOB=$(builder "$HEAD_JOBS")
if [ -n "$JOB" ]; then HEAD_FILE=$(devlab_gitlab_artifact "$JOB"); fi
LIVE=$(devlab_gitlab_live)
export REPO HEAD_SHA HEAD_JOBS HEAD_FILE LIVE
check "main has a .gitlab-ci.yml" 'test -s "$REPO/.gitlab-ci.yml"'
check "the tests of the newest commit on main are green" \
  'any "$HEAD_JOBS" ".stage == \"test\" and .status == \"success\""'
check "its build is green and keeps the program hello as an artifact" 'test -n "$HEAD_FILE"'
check "production runs the newest commit, with the program from the artifact" \
  'test -n "$HEAD_FILE" && test "$LIVE" = "$HEAD_SHA $HEAD_FILE"'
if [ "$HEAD_JOBS" = "[]" ] && [ -s "$REPO/.gitlab-ci.yml" ]; then
  info "Your last push started no pipeline. Build -> Pipeline editor shows whether GitLab can read the file."
fi

OPEN=yes
if ! devlab_gitlab_main_open; then
  OPEN=no
  info "main doesn't allow force pushes, so the check couldn't take back its own commits and sends none. Switch them on (Settings, Repository, Protected branches) and check again."
fi
if [ -n "$HEAD_FILE" ] && [ "$OPEN" = yes ]; then
  # A merge request: only tests.
  echo "A line from the check." >>"$REPO/README.md"
  MR_SHA=$(devlab_gitlab_push "a merge request" devlab-check-mr)
  # GitLab may need a moment until it knows the new branch.
  for _ in $(seq 10); do
    devlab_gitlab_project POST /merge_requests '{"source_branch":"devlab-check-mr","target_branch":"main",
      "title":"devlab check: a merge request"}' >/dev/null 2>&1 && break
    sleep 1
  done
  MR_JOBS=$(devlab_gitlab_jobs "$MR_SHA" 120 merge_request_event)
  MR_OTHER=$(devlab_gitlab_project GET "/pipelines?sha=$MR_SHA" |
    jq 'map(select(.source != "merge_request_event")) | length')
  export MR_JOBS MR_OTHER
  check "a merge request only runs the tests" \
    'all "$MR_JOBS" ".stage == \"test\" and .status == \"success\"" && test "$MR_OTHER" = 0'
  if [ "$MR_OTHER" != 0 ]; then
    info "The branch of the merge request started a pipeline of its own, too. The part workflow: rules: decides when a pipeline starts."
  fi

  # A good commit on main: it waits, and goes live when somebody starts it.
  echo "Another line from the check." >>"$REPO/README.md"
  GOOD_SHA=$(devlab_gitlab_push "good")
  GOOD_JOBS=$(devlab_gitlab_jobs "$GOOD_SHA" 120)
  GOOD_FILE=$(devlab_gitlab_artifact "$(builder "$GOOD_JOBS")")
  STILL=$(devlab_gitlab_live)
  export GOOD_JOBS STILL
  check "after a push to main the deployment waits, and production stays as it was" \
    'any "$GOOD_JOBS" ".stage == \"deploy\" and .status == \"manual\"" && test "$STILL" = "$LIVE"'
  DEPLOY=$(jq '[.[] | select(.stage == "deploy" and .status == "manual")][0].id // empty' <<<"$GOOD_JOBS")
  WANT="$GOOD_SHA $GOOD_FILE"
  AFTER=$STILL
  if [ -n "$DEPLOY" ]; then
    devlab_gitlab_project POST "/jobs/$DEPLOY/play" >/dev/null
    # Program and version don't change in the same moment, so only the right pair ends this early.
    for _ in $(seq 45); do
      AFTER=$(devlab_gitlab_live)
      [ "$AFTER" != "$WANT" ] || break
      sleep 1
    done
  fi
  export AFTER DEPLOY WANT
  check "when somebody starts it, production runs the new version from the artifact" \
    'test -n "$DEPLOY" && test "$AFTER" = "$WANT"'

  # A failing test.
  cat >"$REPO/devlab_check_test.go" <<'GO'
package main

import "testing"

func TestDevlabCheck(t *testing.T) { t.Fatal("devlab: this test fails on purpose") }
GO
  BAD_SHA=$(devlab_gitlab_push "failing test")
  BAD_JOBS=$(devlab_gitlab_jobs "$BAD_SHA" 120)
  export BAD_JOBS
  check "when a test fails, nothing is built and nothing can be deployed" \
    'any "$BAD_JOBS" ".stage == \"test\" and .status == \"failed\"" &&
      all "$BAD_JOBS" ".stage == \"test\" or .status == \"skipped\""'
else
  check "a merge request only runs the tests (needs a green build first)" 'false'
  check "after a push to main the deployment waits (needs a green build first)" 'false'
  check "when somebody starts it, production runs the new version (needs a green build first)" 'false'
  check "when a test fails, nothing is built and nothing can be deployed (needs a green build first)" 'false'
fi
finish
