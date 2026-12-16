#!/usr/bin/env bash
# Lab 5.5 (ci): acme/hello without any pipeline, and a fresh Jenkins with the job `hello`.
# Safe to run more than once.
set -euo pipefail
# shellcheck source=/dev/null
source /opt/devlab/lib/jenkins.sh

devlab_ci_reset
dir=$(mktemp -d)
trap 'rm -rf "$dir"' EXIT
devlab_hello_files "$dir/hello"
devlab_hello_publish "$dir/hello"
echo "Starting Jenkins..."
devlab_jenkins_start "$(devlab_hello_registry_token jenkins)"

# The tutorial's practice files.
lab=/opt/devlab/run/5.5-jenkins/files
install -d -o learner -g learner -m 755 /home/learner/practice
install -o learner -g learner -m 644 "$lab/Jenkinsfile" "$lab/job.xml" /home/learner/practice/

echo "Lab ready: Jenkins runs at port 8080; its job hello finds no Jenkinsfile in acme/hello yet."
