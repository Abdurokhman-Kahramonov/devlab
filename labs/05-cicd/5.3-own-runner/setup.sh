#!/usr/bin/env bash
# Lab 5.3 (ci): acme/hello with the pipeline of 5.1 and no runner, so its run waits.
# Safe to run more than once.
set -euo pipefail
# shellcheck source=/dev/null
source /opt/devlab/lib/hello-repo.sh

devlab_ci_reset
# The module's own runner goes away, on the machine and on the server.
systemctl disable --now gitea-runner >/dev/null 2>&1 || true
rm -f /etc/systemd/system/gitea-runner.service
systemctl daemon-reload
rm -rf /var/lib/gitea-runner
for id in $(devlab_gitea_api GET /admin/actions/runners | jq -r '.runners[].id'); do
  devlab_gitea_api DELETE "/admin/actions/runners/$id"
done

dir=$(mktemp -d)
trap 'rm -rf "$dir"' EXIT
devlab_hello_files "$dir/hello"
devlab_hello_workflow "$dir/hello" test
devlab_hello_publish "$dir/hello"

# The tutorial's practice file.
install -d -o learner -g learner -m 755 /home/learner/practice
install -o learner -g learner -m 644 /opt/devlab/run/5.3-own-runner/files/who.yml /home/learner/practice/

echo "Lab ready: the server has no runner, and a run of acme/hello is waiting."
