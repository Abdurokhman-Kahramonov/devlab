#!/usr/bin/env bash
# Lab 5.2 check. Commands are single-quoted on purpose (they run later, in check()).
# The pipeline is judged by what it does with commits of the check (D48): one good and one with a
# failing test on main, and a pull request. All of it is taken back.
# shellcheck disable=SC2016
# shellcheck source=/dev/null
source /opt/devlab/lib/check.sh
# shellcheck source=/dev/null
source /opt/devlab/lib/hello-repo.sh
cleanup() {
  local name
  # Also the container of an interrupted check: it would keep the port.
  for name in $(docker ps -aq --filter name=devlab-check-hello-); do docker rm -f "$name" >/dev/null 2>&1; done
  devlab_hello_check_cleanup
}
devlab_hello_check_trap cleanup

devlab_hello_clone
export REPO=$DEVLAB_CHECK_DIR/hello
HEAD_SHA=$(git -C "$REPO" rev-parse HEAD)
HEAD_RUN=$(devlab_hello_run "$HEAD_SHA" 120 push)
export HEAD_SHA HEAD_RUN
export -f devlab_hello_images devlab_registry_list devlab_gitea_api
export DEVLAB_GITEA_STATE DEVLAB_GITEA_URL
check "the newest run on main is green" 'test "$HEAD_RUN" = success'
check "the registry has the image ci:3000/acme/hello:<newest commit>" 'devlab_hello_images | grep -qx "$HEAD_SHA"'

if [ "$HEAD_RUN" = success ] && devlab_hello_images | grep -qx "$HEAD_SHA"; then
  echo "A line from the check." >>"$REPO/README.md"
  devlab_hello_main_push "good" 120
  export GOOD_SHA=$MAIN_SHA GOOD_RUN=$MAIN_RUN
  check "a new commit on main gets its own image" \
    'test "$GOOD_RUN" = success && devlab_hello_images | grep -qx "$GOOD_SHA"'
  NAME=$(devlab_check_name hello)
  export NAME
  docker run -d --rm --name "$NAME" -p 127.0.0.1:18082:8080 "ci:3000/acme/hello:$GOOD_SHA" >/dev/null 2>&1
  retry "the app in this image names the commit as its version" 8 \
    'curl -fs -m 3 http://127.0.0.1:18082/ | grep -q -- "$GOOD_SHA"'
  ANSWER=$(curl -fs -m 3 http://127.0.0.1:18082/)
  if grep -q " dev " <<<"$ANSWER"; then
    info "The app says its version is \"dev\": the image was built without --build-arg VERSION=..."
  fi
  docker rm -f "$NAME" >/dev/null 2>&1

  # A pull request with the same kind of change, from a branch.
  echo "Another line from the check." >>"$REPO/README.md"
  read -r _ PR_SHA <<<"$(devlab_hello_propose pull-request)"
  PR_RUN=$(devlab_hello_run "${PR_SHA:-none}" 120 pull_request)
  # A push to the branch may have started a run of its own, which could still build an image.
  devlab_hello_run "${PR_SHA:-none}" 120 >/dev/null
  export PR_SHA PR_RUN
  check "a pull request is tested, but gets no image" \
    'test "$PR_RUN" = success && images=$(devlab_hello_images) && ! grep -qx "$PR_SHA" <<<"$images"'

  cat >"$REPO/devlab_check_test.go" <<'GO'
package main

import "testing"

func TestDevlabCheck(t *testing.T) { t.Fatal("devlab: this test fails on purpose") }
GO
  devlab_hello_main_push "failing test" 120
  export BAD_SHA=$MAIN_SHA BAD_RUN=$MAIN_RUN
  check "a commit whose tests fail gets no image" \
    'test "$BAD_RUN" = failure && images=$(devlab_hello_images) && ! grep -qx "$BAD_SHA" <<<"$images"'
else
  check "a new commit on main gets its own image (needs the lines above first)" 'false'
  check "the app in this image names the commit as its version (needs an image first)" 'false'
  check "a pull request is tested, but gets no image (needs the lines above first)" 'false'
  check "a commit whose tests fail gets no image (needs the lines above first)" 'false'
fi

# Everything that was ever committed, and the log of every job.
export SCANNED=yes
{
  git -C "$REPO" log --all -p --format=%B
  RUNS=$(devlab_gitea_api GET "/repos/$DEVLAB_HELLO/actions/runs?limit=50") || SCANNED=no
  while read -r run attempts; do
    [ -n "$run" ] || continue
    for attempt in $(seq "$attempts"); do
      JOBS=$(devlab_hello_jobs "$run" "$attempt") || SCANNED=no
      while read -r job result; do
        [ -n "$job" ] || continue
        # A job that was skipped, or stopped before it began, has no log.
        devlab_gitea_api GET "/repos/$DEVLAB_HELLO/actions/jobs/$job/logs" ||
          [[ "$result" != success && "$result" != failure ]] || SCANNED=no
      done < <(jq -r '.jobs[]? | "\(.id) \(.conclusion)"' <<<"$JOBS")
    done
  done < <(jq -r '.workflow_runs[]? | "\(.id) \(.run_attempt // 1)"' <<<"$RUNS")
} >"$DEVLAB_CHECK_DIR/text" 2>/dev/null
LEAKS=$(devlab_hello_leaks "$DEVLAB_CHECK_DIR/text")
export LEAKS
if [ "$HEAD_RUN" = success ] && devlab_hello_images | grep -qx "$HEAD_SHA"; then
  check "no token and no password in the repository or the logs" 'test "$SCANNED" = yes && test -z "$LEAKS"'
else
  check "no token and no password in the repository or the logs (needs an image first)" 'false'
fi
if [ -n "$LEAKS" ]; then
  info "Found: $LEAKS. A secret that was in Git once is not a secret any more: delete the token on the web page and create a new one. To get it out of the history too, reset and start again."
elif [ "$SCANNED" != yes ]; then
  info "The Git server didn't give all of its runs and their logs. Check again in a moment."
fi
finish
