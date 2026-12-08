#!/usr/bin/env bash
# Lab 2.9 solution: installs /usr/local/bin/deploy. Deploying is left to the check.
set -euo pipefail

cat >/usr/local/bin/deploy <<'SCRIPT'
#!/usr/bin/env bash
# deploy VERSION: switch /opt/hello/current to releases/VERSION, restart hello, and roll back to
# the release that ran before when the new one doesn't answer /health within 30 seconds.
set -euo pipefail

APP=/opt/hello
LOG=/var/log/deploy.log
HEALTH=http://127.0.0.1:8080/health

log() { echo "$(date -Is) $*" >>"$LOG"; }

# Replace the symlink in one step: make the new link under another name, then rename it over the
# old one (mv -T: treat current as a file, don't move into the folder it points to).
switch_to() {
  ln -sfn "$1" "$APP/current.new"
  mv -T "$APP/current.new" "$APP/current"
}

healthy_within() {
  local deadline=$((SECONDS + $1))
  while [ "$SECONDS" -lt "$deadline" ]; do
    if curl -fs -m 2 "$HEALTH" >/dev/null; then return 0; fi
    sleep 1
  done
  return 1
}

if [ "$#" -ne 1 ] || [ -z "$1" ]; then
  echo "usage: deploy VERSION" >&2
  exit 2
fi
version=$1
if [[ ! $version =~ ^[0-9]+\.[0-9]+\.[0-9]+$ ]] || [ ! -x "$APP/releases/$version/app" ]; then
  log "deploy $version: refused, no such release"
  echo "deploy: no release $version in $APP/releases" >&2
  exit 1
fi

previous=$(readlink "$APP/current")
log "deploy $version: starting (current is $previous)"
switch_to "$APP/releases/$version"
systemctl restart hello.service
if healthy_within 30; then
  log "deploy $version: OK"
  echo "deployed $version"
  exit 0
fi

log "deploy $version: no answer on /health in 30 s, rolling back to $previous"
switch_to "$previous"
systemctl restart hello.service
if healthy_within 30; then
  log "deploy $version: FAILED, rolled back to $previous"
else
  log "deploy $version: FAILED, and $previous doesn't answer either"
fi
echo "deploy: $version is not healthy, rolled back to $previous" >&2
exit 1
SCRIPT
chmod 755 /usr/local/bin/deploy
