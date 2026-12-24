#!/usr/bin/env bash
# Lab 8.5 check. Commands are single-quoted on purpose (they run later, in check()).
# The gate is judged by what it does with three commits of the check on main (D48): the same Dockerfile
# on a base image without known holes, on an old one, and on one whose worst hole is HIGH. The old one
# isn't the one setup planted, so a list of ignored findings doesn't help. The learner's image is
# scanned by the check itself, with the same database. All of it is taken back.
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
SHAS=()
cleanup() {
  local status=0 name image version
  # Also the container of an interrupted check: it would keep the port.
  for name in $(docker ps -aq --filter name=devlab-check-hello-); do docker rm -f "$name" >/dev/null 2>&1; done
  devlab_hello_check_cleanup || status=$?
  if [ -n "$IMAGE" ]; then docker image rm "$IMAGE" >/dev/null 2>&1; fi
  # What the runner built and didn't push stays in this Docker.
  for name in "${SHAS[@]}"; do docker image rm "ci:3000/acme/hello:$name" >/dev/null 2>&1; done
  # What a wrong pipeline has pushed for the check's commits under another name.
  while read -r image version _; do
    for name in "${SHAS[@]}"; do
      if [ "$image" != hello ] && [ "$version" = "$name" ]; then
        devlab_gitea_api DELETE "/packages/acme/container/${image//\//%2F}/$version" >/dev/null 2>&1
      fi
    done
  done < <(devlab_registry_pushes)
  return "$status"
}
# Right after a boot, the server needs a moment.
if ! devlab_gitea_wait 60 >/dev/null 2>&1; then
  check "the Git server answers" 'false'
  info "Gitea doesn't answer on port 3000: sudo systemctl status gitea"
  finish
fi
devlab_hello_check_trap cleanup

# dockerfile <base image> [line]: the only difference between the check's commits is the base, and one
# more line after it.
dockerfile() {
  rm -rf "$REPO/Dockerfile"
  cat >"$REPO/Dockerfile" <<FILE
FROM $1
${2:-}
ARG VERSION=dev
ENV APP_VERSION=\$VERSION
COPY hello /hello
USER 65534
EXPOSE 8080
ENTRYPOINT ["/hello"]
FILE
}

if ! devlab_hello_clone 2>/dev/null; then
  check "the repository acme/hello can be cloned" 'false'
  info "The Git server didn't give out acme/hello. If the VM has just started, check again in a moment."
  finish
fi
export REPO=$DEVLAB_CHECK_DIR/hello
HEAD_SHA=$(git -C "$REPO" rev-parse HEAD)
HEAD_RUN=$(devlab_hello_run "$HEAD_SHA" 120 push)
export HEAD_SHA HEAD_RUN
export -f devlab_hello_images devlab_registry_list devlab_gitea_api
export DEVLAB_GITEA_STATE DEVLAB_GITEA_URL
check "the newest run on main is green" 'test "$HEAD_RUN" = success'
if [ "$HEAD_RUN" != success ]; then
  info "The run of the newest commit on main: $HEAD_RUN. Look at it on the page Actions. If the scan stopped it, the gate works: repair the image next, and the run is green again."
fi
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
check "the app still runs in it and names the commit as its version" 'test -n "$HEAD_SHA" && grep -qF -- "$HEAD_SHA" <<<"$ANSWER"'
if [ -n "$HOLES" ] && [ "$HOLES" != 0 ]; then
  info "The check's own scan found $HOLES in it. Look at the line FROM in the Dockerfile."
elif [ -z "$HOLES" ] && [ -n "$IMAGE" ]; then
  info "The check could not get or scan this image. Trivy here can't look into images with Java programs."
fi

if [ "$HEAD_RUN" = success ]; then
  dockerfile "$DEVLAB_SECTOOLS_CLEAN"
  devlab_hello_main_push "clean base image" 120
  export GOOD_SHA=$MAIN_SHA GOOD_RUN=$MAIN_RUN
  SHAS+=("$MAIN_SHA")
  check "a commit with a clean base image is green and gets its image" \
    'test "$GOOD_RUN" = success && devlab_hello_images | grep -qx "$GOOD_SHA"'
  if [ "$GOOD_RUN" = failure ]; then
    info "The check's Dockerfile is based on $DEVLAB_SECTOOLS_CLEAN, which has no HIGH or CRITICAL finding with a fix, and copies the program hello that the pipeline builds first. Does your scan fail on other findings too?"
  fi

  if ! BEFORE=$(devlab_registry_pushes); then
    check "the registry answers" 'false'
    info "Gitea didn't give the list of images. Check again in a moment."
    finish
  fi
  dockerfile "${DEVLAB_SECTOOLS_IMAGES[1]%% *}"
  devlab_hello_main_push "old base image" 120
  export BAD_RUN=$MAIN_RUN
  SHAS+=("$MAIN_SHA")
  # An Alpine whose list of packages names an old zlib: two holes with a fix, both HIGH.
  dockerfile "$DEVLAB_SECTOOLS_CLEAN" "RUN sed -i '/^P:zlib\$/,/^V:/s/^V:.*/V:1.3.1-r0/' /lib/apk/db/installed"
  devlab_hello_main_push "old package" 120
  export HIGH_RUN=$MAIN_RUN
  SHAS+=("$MAIN_SHA")
  # Any push counts: under another tag, under another name, or onto a tag that was there before.
  NEW=$(comm -13 <(printf '%s\n' "$BEFORE") <(devlab_registry_pushes || echo unknown))
  export NEW
  check "a commit with an old base image is red" 'test "$GOOD_RUN" = success && test "$BAD_RUN" = failure'
  check "so is one whose worst hole is HIGH" 'test "$GOOD_RUN" = success && test "$HIGH_RUN" = failure'
  check "nothing of these two reaches the registry" \
    'test "$GOOD_RUN" = success && test "$BAD_RUN" = failure && test "$HIGH_RUN" = failure && test -z "$NEW"'
  if [ "$BAD_RUN" = success ]; then
    info "The pipeline let an image based on ${DEVLAB_SECTOOLS_IMAGES[1]%% *} through. Trivy only prints its findings unless --exit-code says otherwise."
  elif [ "$BAD_RUN" = failure ] && [ "$HIGH_RUN" = success ]; then
    info "The pipeline stops CRITICAL holes, but not HIGH ones. --severity takes a list."
  elif [ "$BAD_RUN" = failure ] && [ -n "$NEW" ]; then
    info "The run was red, but something was pushed already: $(cut -d' ' -f1,2 <<<"$NEW" | grep -v sha256: | tr ' ' ':' | cut -c1-40 | paste -sd ' ' -). The scan has to come before every docker push."
  fi
else
  check "a commit with a clean base image is green and gets its image (needs a green run first)" 'false'
  check "a commit with an old base image is red (needs a green run first)" 'false'
  check "so is one whose worst hole is HIGH (needs a green run first)" 'false'
  check "nothing of these two reaches the registry (needs a green run first)" 'false'
fi
finish
