#!/usr/bin/env bash
# Lab 8.5 (ci): acme/hello with the pipeline of 5.2, whose image is based on an old Alpine since the
# last commit (sectools.sh: DEVLAB_SECTOOLS_IMAGES, D61). Safe to run more than once.
set -euo pipefail
# shellcheck source=/dev/null
source /opt/devlab/lib/hello-repo.sh
# shellcheck source=/dev/null
source /opt/devlab/lib/sectools.sh

devlab_ci_reset
devlab_sectools_ci
dir=$(mktemp -d)
trap 'rm -rf "$dir"' EXIT
repo=$dir/hello
devlab_hello_files "$repo"
# Without a workflow, this push starts no run.
devlab_hello_publish "$repo" REGISTRY_TOKEN "$(devlab_hello_registry_token pipeline)"
devlab_hello_workflow "$repo" image
devlab_hello_commit "$repo" "A pipeline: test, build, push"
cat >"$repo/Dockerfile" <<'FILE'
# Holds only the program: build it first with  CGO_ENABLED=0 go build -o hello .
# On Alpine, so that there is a shell in the container when something breaks.
FROM alpine:3.18.0
ARG VERSION=dev
ENV APP_VERSION=$VERSION
COPY hello /hello
USER 65534
EXPOSE 8080
ENTRYPOINT ["/hello"]
FILE
devlab_hello_commit "$repo" "Use Alpine as base image, for a shell" Sam
devlab_gitea_git "$repo" push -q "$DEVLAB_GITEA_URL/$DEVLAB_HELLO" main
sudo -iu learner git -C /home/learner/hello pull -q

echo "Waiting for the pipeline to build the image..."
if [ "$(devlab_hello_run "$(git -C "$repo" rev-parse HEAD)" 180 push)" != success ]; then
  echo "The first run of the pipeline failed." >&2
  exit 1
fi
echo "Lab ready: the newest image of acme/hello is in the registry, with known holes in it."
