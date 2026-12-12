#!/usr/bin/env bash
# Lab 3.1 (docker): the new home page in ~/site, an empty ~/answers, and a running container
# `legacy-app` (alpine) that printed one token to its log and keeps another in /srv/secret.txt.
# Safe to run more than once: Docker goes back to its clean state first.
set -euo pipefail
# shellcheck source=/dev/null
source /opt/devlab/lib/docker.sh

LAB=3.1-run-containers
ANSWERS=/var/lib/devlab/$LAB
HOME_DIR=/home/learner

# No containers, volumes or networks; only the pinned images (undoes an earlier attempt).
devlab_docker_reset

# `head` closes the pipe early, so `tr` ends with SIGPIPE; under pipefail that is the pipeline's
# status, hence `|| true` (the output is complete).
rand() { tr -dc 'a-z0-9' </dev/urandom | head -c "$1" || true; }
release=$(rand 8)
log_token=LOG-$(rand 10)
file_token=FILE-$(rand 10)

rm -rf "$ANSWERS" "$HOME_DIR/site" "$HOME_DIR/answers"
install -d -m 700 "$ANSWERS"
install -d -o learner -g learner -m 755 "$HOME_DIR/site" "$HOME_DIR/answers"

cat >"$ANSWERS/index.html" <<HTML
<!DOCTYPE html>
<html lang="en">
<head><meta charset="utf-8"><title>Acme Tea Co.</title></head>
<body>
  <h1>Acme Tea Co.</h1>
  <p>Fresh tea, shipped from a container.</p>
  <p>Release $release</p>
</body>
</html>
HTML
install -o learner -g learner -m 644 "$ANSWERS/index.html" "$HOME_DIR/site/index.html"
printf '%s\n' "$log_token" >"$ANSWERS/log-token"
printf '%s\n' "$file_token" >"$ANSWERS/secret-token"
chmod 600 "$ANSWERS"/*

# legacy-app: the tokens go in with `docker exec`, so they don't show up in `docker inspect`
# (its command and environment). Writing to PID 1's stdout puts a line into `docker logs`.
docker run -d --pull=never --name legacy-app alpine:3.25 sleep infinity >/dev/null
docker exec legacy-app sh -c "mkdir -p /srv && echo '$file_token' > /srv/secret.txt"
docker exec legacy-app sh -c "
  echo 'legacy-app 2.3 starting' > /proc/1/fd/1
  echo 'loading settings from /srv' > /proc/1/fd/1
  echo 'session token: $log_token' > /proc/1/fd/1
  echo 'ready' > /proc/1/fd/1"
# The lab is useless if the log line didn't arrive; fail setup rather than leave a broken lab.
# The log is captured first: `docker logs | grep -q` could end with SIGPIPE under pipefail.
log_arrived() {
  local logs
  logs=$(docker logs legacy-app 2>&1) || return 1
  grep -qF "$log_token" <<<"$logs"
}
for _ in $(seq 10); do
  log_arrived && break
  sleep 1
done
log_arrived

echo "Lab ready: ~/site/index.html, legacy-app running, Docker $(docker version -f '{{.Server.Version}}')."
