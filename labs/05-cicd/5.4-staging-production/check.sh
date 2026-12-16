#!/usr/bin/env bash
# Lab 5.4 check. Commands are single-quoted on purpose (they run later, in check()).
# The road is judged by sending commits of the check along it (D48): one to staging and, by hand, to
# production, one version that doesn't exist, and one with a failing test. All of it is taken back.
# shellcheck disable=SC2016
# shellcheck source=/dev/null
source /opt/devlab/lib/check.sh
# shellcheck source=/dev/null
source /opt/devlab/lib/hello-repo.sh
devlab_hello_check_trap

IMAGE=ci:3000/acme/hello
# The images the ready pods of a namespace really run, as digests.
pod_images() {
  kubectl -n "$1" get pods -l app=hello -o json | jq -r '[.items[]
    | select(.metadata.deletionTimestamp == null)
    | .status.containerStatuses[]? | select(.ready) | .imageID] | unique | join(" ")'
}
# answers <namespace> <commit>: the app there names this commit as its version, three times in a row.
answers() {
  for _ in 1 2 3; do
    curl -fs -m 3 -H "Host: $1" http://127.0.0.1/ | grep -q -- "$2" || return 1
  done
}
export -f devlab_hello_running pod_images answers
export IMAGE

devlab_hello_clone
REPO=$DEVLAB_CHECK_DIR/hello
HEAD_SHA=$(git -C "$REPO" rev-parse HEAD)
HEAD_RUN=$(devlab_hello_run "$HEAD_SHA" 150 push)
export HEAD_SHA HEAD_RUN
check "the newest run on main is green" 'test "$HEAD_RUN" = success'
retry "staging runs the newest commit of main" 15 \
  'test "$(devlab_hello_running staging)" = "$IMAGE:$HEAD_SHA" && answers staging "$HEAD_SHA"'
retry "production runs the newest commit of main" 15 \
  'test "$(devlab_hello_running production)" = "$IMAGE:$HEAD_SHA" && answers production "$HEAD_SHA"'
PRODUCTION=$(devlab_hello_running production)
export PRODUCTION

GOOD_SHA="" GOOD_RUN=none
if [ "$HEAD_RUN" = success ] && grep -qE '^ *(staging|["'\'']staging["'\'']) *:' "$REPO"/.github/workflows/*.y*ml; then
  echo "A line from the check." >>"$REPO/README.md"
  devlab_hello_main_push "good" 180
  GOOD_SHA=$MAIN_SHA GOOD_RUN=$MAIN_RUN
elif [ "$HEAD_RUN" = success ]; then
  info "No workflow on main has a job named staging, as task 1 asks, so the check sent no commit of its own."
fi
export GOOD_SHA GOOD_RUN
if [ "$GOOD_RUN" = success ]; then
  retry "a new commit is on staging without anybody's help" 15 \
    'test "$(devlab_hello_running staging)" = "$IMAGE:$GOOD_SHA" && answers staging "$GOOD_SHA"'
  check "production stays as it was" 'test "$(devlab_hello_running production)" = "$PRODUCTION"'
else
  check "a new commit is on staging without anybody's help (the run was: $GOOD_RUN)" 'false'
  check "production stays as it was (needs the line above first)" 'false'
fi

PROMOTED=none
if [ "$GOOD_RUN" = success ]; then
  PROMOTED=$(devlab_hello_dispatch promote.yml "{\"version\":\"$GOOD_SHA\"}" 150)
fi
export PROMOTED
retry "promote.yml brings this version to production" "$([ "$PROMOTED" = success ] && echo 15 || echo 1)" '
  test "$PROMOTED" = success && test "$(devlab_hello_running production)" = "$IMAGE:$GOOD_SHA" &&
    answers production "$GOOD_SHA"'
retry "staging and production run the same image" "$([ "$PROMOTED" = success ] && echo 15 || echo 1)" \
  'test "$PROMOTED" = success && test -n "$(pod_images staging)" && test "$(pod_images staging)" = "$(pod_images production)"'
if [ "$PROMOTED" = refused ]; then
  info "The server doesn't start promote.yml. The file has to be on main in .github/workflows/, with on: workflow_dispatch and the input version."
fi

# Every change of a Deployment's description counts, also one that is taken back.
changes() { kubectl -n production get deployment hello -o jsonpath='{.metadata.generation}'; }
export -f changes
if [ "$PROMOTED" = success ]; then
  CHANGES=$(changes)
  export CHANGES
  UNKNOWN=$(devlab_hello_dispatch promote.yml "{\"version\":\"$(printf 'f%.0s' {1..40})\"}" 150)
  export UNKNOWN
  check "a version without an image makes promote.yml fail" 'test "$UNKNOWN" = failure'
  check "and production is unchanged" \
    'test "$(devlab_hello_running production)" = "$IMAGE:$GOOD_SHA" && test "$(changes)" = "$CHANGES"'
  if [ "$(devlab_hello_running production)" != "$IMAGE:$GOOD_SHA" ]; then
    info "Production now asks for an image that doesn't exist. Look for the image before kubectl set image, not after."
  elif [ "$(changes)" != "$CHANGES" ]; then
    info "promote.yml changed production and took it back. Look for the image first, so that nothing changes at all."
  fi
else
  check "a version without an image makes promote.yml fail (needs a working promote.yml first)" 'false'
  check "and production is unchanged (needs a working promote.yml first)" 'false'
fi

if [ "$GOOD_RUN" = success ]; then
  cat >"$REPO/devlab_check_test.go" <<'GO'
package main

import "testing"

func TestDevlabCheck(t *testing.T) { t.Fatal("devlab: this test fails on purpose") }
GO
  devlab_hello_main_push "failing test" 150
  export BAD_RUN=$MAIN_RUN
  check "a commit whose tests fail doesn't reach staging" \
    'test "$BAD_RUN" = failure && test "$(devlab_hello_running staging)" = "$IMAGE:$GOOD_SHA"'
else
  check "a commit whose tests fail doesn't reach staging (needs a working staging job first)" 'false'
fi
finish
