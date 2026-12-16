#!/usr/bin/env bash
# Lab 5.6 (gitlab): acme/hello on GitLab without a pipeline; nothing on production.
# Safe to run more than once.
set -euo pipefail
# shellcheck source=/dev/null
source /opt/devlab/lib/gitlab.sh

devlab_gitlab_reset
rm -rf /srv/hello/hello /srv/hello/version /var/lib/devlab/check-gitlab
systemctl enable hello >/dev/null 2>&1
dir=$(mktemp -d)
trap 'rm -rf "$dir"' EXIT
devlab_hello_files "$dir/hello"
devlab_gitlab_publish "$dir/hello"

# The tutorial's practice files, and an empty project that everybody may read.
learner=$(devlab_gitlab_api GET '/users?username=learner' | jq '.[0].id')
devlab_gitlab_api POST "/projects/user/$learner" '{"name":"practice","visibility":"public"}' >/dev/null
lab=/opt/devlab/run/5.6-gitlab-ci/files
install -d -o learner -g learner -m 755 /home/learner/practice
install -o learner -g learner -m 644 "$lab/.gitlab-ci.yml" "$lab/menu.txt" /home/learner/practice/

echo "Lab ready: acme/hello is on GitLab, without a pipeline."
