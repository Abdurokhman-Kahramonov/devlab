#!/usr/bin/env bash
# Lab 5.4 (ci): acme/hello with the pipeline of 5.2, and its first image running in staging and
# production, deployed by hand. Safe to run more than once.
set -euo pipefail
# shellcheck source=/dev/null
source /opt/devlab/lib/hello-repo.sh

devlab_ci_reset
dir=$(mktemp -d)
trap 'rm -rf "$dir"' EXIT
devlab_hello_files "$dir/hello"
devlab_hello_workflow "$dir/hello" image
# The secret has to be there before the first push starts the pipeline.
devlab_hello_publish "$dir/hello" REGISTRY_TOKEN "$(devlab_hello_registry_token pipeline)"
sha=$(git -C "$dir/hello" rev-parse HEAD)
echo "Waiting for the first image..."
if [ "$(devlab_hello_run "$sha" 180 push)" != success ]; then
  echo "The first run of the pipeline failed." >&2
  exit 1
fi
devlab_hello_environments "ci:3000/acme/hello:$sha" staging production

# The tutorial's practice files.
install -d -o learner -g learner -m 755 /home/learner/practice
install -o learner -g learner -m 644 /opt/devlab/run/5.4-staging-production/files/release.yml \
  /home/learner/practice/

echo "Lab ready: staging and production run the first version of hello, deployed by hand."
