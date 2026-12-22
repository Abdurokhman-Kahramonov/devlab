#!/usr/bin/env bash
# Lab 8.5 check. Commands are single-quoted on purpose (they run later, in check()).
# The gate is judged by what it does with two commits of the check on main (D48): the same Dockerfile
# on a base image without known holes, and on an old one. The old one isn't the one setup planted, so
# a list of ignored findings doesn't help. The learner's image is scanned by the check itself, with
# the same database. All of it is taken back.
# shellcheck disable=SC2016
# shellcheck source=/dev/null
source /opt/devlab/lib/check.sh
# shellcheck source=/dev/null
source /opt/devlab/lib/hello-repo.sh
# shellcheck source=/dev/null
source /opt/devlab/lib/sectools.sh
# Trivy reads settings and ignore files from the current folder.
cd / || exit 1
IMAGE=""
cleanup() {
  if [ -n "$IMAGE" ]; then docker image rm "$IMAGE" >/dev/null 2>&1; fi
  devlab_hello_check_cleanup
}
devlab_hello_check_trap cleanup

# dockerfile <base image>: the only difference between the check's two commits is the base.
dockerfile() {
  rm -rf "$REPO/Dockerfile"
  cat >"$REPO/Dockerfile" <<FILE
FROM $1
ARG VERSION=dev
ENV APP_VERSION=\$VERSION
COPY hello /hello
USER 65534
EXPOSE 8080
ENTRYPOINT ["/hello"]
FILE
}

devlab_hello_clone
export REPO=$DEVLAB_CHECK_DIR/hello
HEAD_SHA=$(git -C "$REPO" rev-parse HEAD)
HEAD_RUN=$(devlab_hello_run "$HEAD_SHA" 120 push)
export HEAD_SHA HEAD_RUN
export -f devlab_hello_images devlab_gitea_api
export DEVLAB_GITEA_STATE DEVLAB_GITEA_URL
check "the newest run on main is green" 'test "$HEAD_RUN" = success'
check "the registry has the image ci:3000/acme/hello:<newest commit>" 'devlab_hello_images | grep -qx "$HEAD_SHA"'

HOLES="" ANSWER=""
if devlab_hello_images | grep -qx "$HEAD_SHA"; then
  IMAGE=ci:3000/acme/hello:$HEAD_SHA
  # What the registry has counts, not what the runner left in this Docker under the same name.
  docker image rm "$IMAGE" >/dev/null 2>&1
  if docker pull -q "$IMAGE" >/dev/null 2>&1; then
    HOLES=$(devlab_trivy_fixable "$IMAGE" 2>/dev/null)
    NAME=$(devlab_check_name hello)
    docker run -d --rm --name "$NAME" -p 127.0.0.1:18085:8080 "$IMAGE" >/dev/null 2>&1
    for _ in $(seq 8); do
      if ANSWER=$(curl -fs -m 3 http://127.0.0.1:18085/); then break; fi
      sleep 1
    done
    docker rm -f "$NAME" >/dev/null 2>&1
  fi
fi
export HOLES ANSWER
check "this image has no HIGH or CRITICAL hole that has a fix" 'test "$HOLES" = 0'
check "the app still runs in it and names the commit as its version" 'grep -qF -- "$HEAD_SHA" <<<"$ANSWER"'
if [ -n "$HOLES" ] && [ "$HOLES" != 0 ]; then
  info "The check's own scan found $HOLES in it. Look at the first line of the Dockerfile."
fi

if [ "$HEAD_RUN" = success ]; then
  dockerfile "$DEVLAB_SECTOOLS_CLEAN"
  devlab_hello_main_push "clean base image" 120
  export GOOD_SHA=$MAIN_SHA GOOD_RUN=$MAIN_RUN
  check "a commit with a clean base image is green and gets its image" \
    'test "$GOOD_RUN" = success && devlab_hello_images | grep -qx "$GOOD_SHA"'
  if [ "$GOOD_RUN" = failure ]; then
    info "The check's Dockerfile is based on $DEVLAB_SECTOOLS_CLEAN, which has no HIGH or CRITICAL finding with a fix, and copies the program hello that the pipeline builds first. Does your scan fail on other findings too?"
  fi

  BEFORE=$(devlab_hello_images)
  dockerfile "${DEVLAB_SECTOOLS_IMAGES[1]%% *}"
  devlab_hello_main_push "old base image" 120
  export BAD_RUN=$MAIN_RUN
  # Any new version counts, also one under another tag.
  NEW=$(comm -13 <(printf '%s\n' "$BEFORE") <(devlab_hello_images || echo unknown))
  export NEW
  check "a commit with an old base image is red" 'test "$GOOD_RUN" = success && test "$BAD_RUN" = failure'
  check "nothing of it reaches the registry" 'test "$GOOD_RUN" = success && test "$BAD_RUN" = failure && test -z "$NEW"'
  if [ "$BAD_RUN" = success ]; then
    info "The pipeline let an image based on ${DEVLAB_SECTOOLS_IMAGES[1]%% *} through. Trivy only prints its findings unless --exit-code says otherwise."
  elif [ "$BAD_RUN" = failure ] && [ -n "$NEW" ]; then
    info "The run was red, but the image was in the registry already. The scan has to come before every docker push."
  fi
else
  check "a commit with a clean base image is green and gets its image (needs a green run first)" 'false'
  check "a commit with an old base image is red (needs a green run first)" 'false'
  check "nothing of it reaches the registry (needs a green run first)" 'false'
fi
finish
