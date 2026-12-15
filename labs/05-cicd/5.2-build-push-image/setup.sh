#!/usr/bin/env bash
# Lab 5.2 (ci): acme/hello with the pipeline of 5.1 (tests only), main not protected.
# Safe to run more than once.
set -euo pipefail
# shellcheck source=/dev/null
source /opt/devlab/lib/hello-repo.sh

devlab_ci_reset
dir=$(mktemp -d)
trap 'rm -rf "$dir"' EXIT
devlab_hello_files "$dir/hello"
devlab_hello_workflow "$dir/hello" test
devlab_hello_publish "$dir/hello"

# The tutorial's practice files.
lab=/opt/devlab/run/5.2-build-push-image/files
install -d -o learner -g learner -m 755 /home/learner/practice
install -o learner -g learner -m 644 "$lab/Dockerfile" "$lab/ci.yml" /home/learner/practice/

echo "Lab ready: the pipeline of acme/hello runs the tests; there is no image in the registry yet."
