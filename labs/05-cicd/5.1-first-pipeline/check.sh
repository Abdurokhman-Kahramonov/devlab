#!/usr/bin/env bash
# Lab 5.1 check. Commands are single-quoted on purpose (they run later, in check()).
# The pipeline is judged by what it does with two pull requests of the check (D48), not by its text.
# shellcheck disable=SC2016
# shellcheck source=/dev/null
source /opt/devlab/lib/check.sh
# shellcheck source=/dev/null
source /opt/devlab/lib/hello-repo.sh
devlab_hello_check_trap

devlab_hello_clone
export REPO=$DEVLAB_CHECK_DIR/hello
HEAD_RUN=none
if find "$REPO/.github/workflows" "$REPO/.gitea/workflows" -name '*.y*ml' 2>/dev/null | grep -q .; then
  HEAD_RUN=$(devlab_hello_run "$(git -C "$REPO" rev-parse HEAD)" 90 push)
fi
export HEAD_RUN
check "main has a workflow, and its newest run for a push is green" 'test "$HEAD_RUN" = success'

BAD_RUN=none BAD_MERGE=skipped GOOD_RUN=none
if [ "$HEAD_RUN" = running ]; then
  info "The newest run on main hasn't finished after 90 seconds. Waiting for a runner? Then compare runs-on: in your workflow with the runner's label, ubuntu-latest."
elif [ "$HEAD_RUN" != none ]; then
  # A test that fails, and one that passes. Both compile, so only `go test` tells them apart.
  cat >"$REPO/devlab_check_test.go" <<'GO'
package main

import "testing"

func TestDevlabCheck(t *testing.T) { t.Fatal("devlab: this test fails on purpose") }
GO
  read -r number sha <<<"$(devlab_hello_propose fails)"
  BAD_RUN=$(devlab_hello_run "${sha:-none}" 90 pull_request)
  # A question, not a merge: the commit is wrong on purpose, so nothing is ever merged. The server
  # answers 405 when the protection of main forbids it, 409 when only the commit is the problem.
  # As the learner, because administrators may have more rights.
  BAD_MERGE=$(devlab_hello_learner POST "/pulls/${number:-0}/merge" \
    "{\"Do\":\"merge\",\"head_commit_id\":\"$(printf '0%.0s' {1..40})\"}" -o /dev/null -w '%{http_code}')
  cat >"$REPO/devlab_check_test.go" <<'GO'
package main

import "testing"

func TestDevlabCheck(t *testing.T) {}
GO
  read -r number sha <<<"$(devlab_hello_propose passes)"
  GOOD_RUN=$(devlab_hello_run "${sha:-none}" 90 pull_request)
fi
export BAD_RUN BAD_MERGE GOOD_RUN
check "a pull request with a failing test turns red" 'test "$BAD_RUN" = failure'
check "the server refuses to merge it" 'test "$BAD_MERGE" = 405'
check "a pull request whose tests pass turns green" 'test "$GOOD_RUN" = success'
if [ "$BAD_RUN" = success ]; then
  info "A pull request with a failing test got a green status. Does the workflow run go test ./...?"
elif [ "$BAD_RUN" = failure ] && [ "$BAD_MERGE" != 405 ]; then
  info "The red pull request could be merged. The protection of main needs a status check whose pattern matches your job, for example: ci / *"
elif [ "$BAD_RUN" = running ]; then
  info "The run for a pull request hasn't finished after 90 seconds. Every job needs runs-on: ubuntu-latest."
elif [ "$HEAD_RUN" != none ] && [ "$HEAD_RUN" != running ] && [ "$BAD_RUN" = none ]; then
  info "No run started for a pull request. Does the workflow have on: pull_request?"
fi
if [ "$BAD_MERGE" = 405 ] && [ "$GOOD_RUN" = success ]; then
  # With on: push for every branch, a second run reports to the same pull request.
  devlab_hello_run "$sha" 90 >/dev/null
  GOOD_MERGE=$(devlab_hello_learner POST "/pulls/${number:-0}/merge" \
    "{\"Do\":\"merge\",\"head_commit_id\":\"$(printf '0%.0s' {1..40})\"}" -o /dev/null -w '%{http_code}')
  export GOOD_MERGE
  check "the server would merge the green one" 'test "$GOOD_MERGE" = 409'
  if [ "$GOOD_MERGE" = 405 ]; then
    info "Even the green pull request can't be merged: the protection waits for a status check that never comes. Compare its pattern with the names of the checks on a pull request."
  fi
else
  check "the server would merge the green one (needs the lines above first)" 'false'
fi

CAN_PUSH=$(devlab_hello_learner GET /branches/main "" | jq -r '.user_can_push')
export CAN_PUSH
check "nobody can push directly to main" 'test "$CAN_PUSH" = false'

# Pull request 1, and what main does now.
PR=$(devlab_gitea_api GET "/repos/$DEVLAB_HELLO/pulls/1" 2>/dev/null) || PR=null
export PR
check "pull request 1 is merged" 'jq -e .merged <<<"$PR"'
export PORT=18081
APP_PID=""
# Built with the Go of this VM, whatever go.mod asks for, and started without any rights: it is
# whatever main contains.
if (cd "$REPO" && rm -f devlab_check_test.go && HOME=/root GOTOOLCHAIN=local CGO_ENABLED=0 go build -o "$DEVLAB_CHECK_DIR/app" .) >/dev/null 2>&1; then
  chmod 711 "$DEVLAB_CHECK_DIR"
  chmod 755 "$DEVLAB_CHECK_DIR/app"
  setpriv --reuid=nobody --regid=nogroup --clear-groups "$DEVLAB_CHECK_DIR/app" >/dev/null 2>&1 9>&- &
  APP_PID=$!
fi
retry "the app on main has the new greeting" 5 \
  'curl -fs -m 3 "http://127.0.0.1:$PORT/" | grep -q "^Welcome to Acme Tea"'
check "its /health still answers {\"status\":\"UP\"}" \
  'test "$(curl -fs -m 3 "http://127.0.0.1:$PORT/health")" = "{\"status\":\"UP\"}"'
if [ -n "$APP_PID" ]; then kill "$APP_PID"; wait "$APP_PID" 2>/dev/null; fi
export TESTS=$DEVLAB_CHECK_DIR/want
devlab_hello_files "$TESTS"
check "the tests are the same as before" 'cmp "$TESTS/main_test.go" "$REPO/main_test.go"'
finish
