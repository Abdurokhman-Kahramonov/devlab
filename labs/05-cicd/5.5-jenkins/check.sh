#!/usr/bin/env bash
# Lab 5.5 check. Commands are single-quoted on purpose (they run later, in check()).
# The Jenkinsfile is judged by what it does with two commits of the check (D48): a good one, whose
# question gets the answer yes, and one with a failing test. All of it is taken back.
# shellcheck disable=SC2016
# shellcheck source=/dev/null
source /opt/devlab/lib/check.sh
# shellcheck source=/dev/null
source /opt/devlab/lib/jenkins.sh
devlab_jenkins_wait 60 >/dev/null 2>&1
devlab_jenkins_check_trap

devlab_hello_clone
export REPO=$DEVLAB_CHECK_DIR/hello
HEAD_SHA=$(git -C "$REPO" rev-parse HEAD)
HEAD_IMAGE=$(devlab_hello_digest "$HEAD_SHA")
RELEASED=$(devlab_hello_digest released)
export HEAD_SHA HEAD_IMAGE RELEASED
check "Jenkins runs" 'systemctl is-active jenkins'
check "main has a Jenkinsfile" 'test -s "$REPO/Jenkinsfile"'
check "the registry has the image ci:3000/acme/hello:<newest commit>" 'test -n "$HEAD_IMAGE"'
check "the newest commit is released: the tag released is the same image" \
  'test -n "$HEAD_IMAGE" && test "$RELEASED" = "$HEAD_IMAGE"'

# Every log so far, for the search for the token; the check's own builds don't count.
{
  git -C "$REPO" log --all -p --format=%B
  for number in $(devlab_jenkins_api '/job/hello/api/json?tree=builds[number]' | jq -r '.builds[].number'); do
    devlab_jenkins_api "/job/hello/$number/consoleText"
  done
} >"$DEVLAB_CHECK_DIR/text" 2>/dev/null

STATE=NONE GOOD_IMAGE="" STILL="" ANSWER=NONE AFTER=""
if [ -s "$REPO/Jenkinsfile" ] && devlab_jenkins_check_begin; then
  echo "A line from the check." >>"$REPO/README.md"
  devlab_hello_main_push "good" 0
  GOOD_SHA=$MAIN_SHA
  read -r NUMBER STATE <<<"$(devlab_jenkins_build 120)"
  GOOD_IMAGE=$(devlab_hello_digest "$GOOD_SHA")
  STILL=$(devlab_hello_digest released)
  if [ "$STATE" = WAITING ]; then
    ANSWER=$(devlab_jenkins_answer "$NUMBER" proceed 60)
    AFTER=$(devlab_hello_digest released)
  fi
fi
export STATE GOOD_IMAGE STILL ANSWER AFTER
check "a build of a new commit pushes its image" 'test -n "$GOOD_IMAGE"'
check "then it waits for a person, and released stays as it was" \
  'test "$STATE" = WAITING && test -n "$GOOD_IMAGE" && test "$STILL" = "$RELEASED"'
check "after the answer yes, released is the new image and the build is green" \
  'test "$ANSWER" = SUCCESS && test -n "$GOOD_IMAGE" && test "$AFTER" = "$GOOD_IMAGE"'
if [ "$STATE" = SUCCESS ]; then
  info "The build went through without asking anybody. The stage Release needs an input { message '...' } before its steps."
elif [ "$STATE" = RUNNING ] || [ "$STATE" = NONE ] && [ -s "$REPO/Jenkinsfile" ]; then
  info "The check's build didn't get to its question within two minutes. Do older builds still wait for an answer? Each of them keeps an executor: answer or abort them on the web page."
elif [ "$STATE" = FAILURE ]; then
  info "The build of a good commit failed. Build Now, then Console Output, shows the reason in its last lines."
fi

if [ -n "$GOOD_IMAGE" ]; then
  cat >"$REPO/devlab_check_test.go" <<'GO'
package main

import "testing"

func TestDevlabCheck(t *testing.T) { t.Fatal("devlab: this test fails on purpose") }
GO
  devlab_hello_main_push "failing test" 0
  read -r _ BAD_STATE <<<"$(devlab_jenkins_build 120)"
  BAD_IMAGE=$(devlab_hello_digest "$MAIN_SHA")
  export BAD_STATE BAD_IMAGE
  check "a commit whose tests fail gets no image and no question" \
    'test "$BAD_STATE" = FAILURE && test -z "$BAD_IMAGE"'
  LEAKS=$(devlab_hello_leaks "$DEVLAB_CHECK_DIR/text")
  export LEAKS
  check "no token and no password in the repository or the logs" 'test -z "$LEAKS"'
  if [ -n "$LEAKS" ]; then
    info "Found: $LEAKS. Use withCredentials and --password-stdin. What was in Git once stays in its history: reset the lab to start with a clean one."
  fi
else
  check "a commit whose tests fail gets no image and no question (needs an image first)" 'false'
  check "no token and no password in the repository or the logs (needs an image first)" 'false'
fi
finish
