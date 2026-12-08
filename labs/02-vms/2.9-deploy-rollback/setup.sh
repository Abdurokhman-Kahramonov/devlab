#!/usr/bin/env bash
# Lab 2.9 (web1): three releases of the hello app in /opt/hello/releases (1.0.0, 1.1.0 and the
# broken 1.2.0), /opt/hello/current -> releases/1.0.0, and hello.service running current/app on
# :8080. No deploy script, no /var/log/deploy.log. Safe to run more than once.
#
# Releases 1.0.0 and 1.1.0 are the go-hello binary (D22) with "hello-release X.Y.Z" appended (an ELF
# program ignores bytes after its end), so each release is a different file and the check can tell
# from /proc/PID/exe which release a process was started from, even for a copied folder. 1.2.0
# (a small Python 3 program) starts and keeps running, but its /health answers 503 because a
# migration failed: systemd says "active", only a health check shows the release is broken.
set -euo pipefail
# shellcheck source=/dev/null
source /opt/devlab/lib/apps.sh

LAB=2.9-deploy-rollback
STATE=/var/lib/devlab/$LAB

# Start/Reset restore the clean snapshot first, so this only matters when setup runs again on a VM
# where the learner already worked: no deploy script, no log, the unit as setup writes it.
systemctl disable --now hello.service >/dev/null 2>&1 || true
rm -rf /etc/systemd/system/hello.service.d
systemctl reset-failed hello.service >/dev/null 2>&1 || true
rm -rf /opt/hello
rm -f /usr/local/bin/deploy /var/log/deploy.log /var/log/deploy.log.*
# A folder an earlier check kept aside (current-saved*) belongs to the old attempt; start clean.
rm -rf "$STATE"/current-saved* "$STATE"/check.*

# The check watches with strace how deploy replaces `current` (is it ever missing?). Usually part
# of the Ubuntu image already; then this is a no-op.
devlab_apt_install strace

install -d -m 700 "$STATE"
echo "Installing go-hello..."
devlab_install_go_hello "$STATE/build"

install -d -m 755 /opt/hello /opt/hello/releases
for version in 1.0.0 1.1.0; do
  dir=/opt/hello/releases/$version
  install -d -m 755 "$dir"
  cat "$STATE/build/go-hello" >"$dir/app"
  printf '\nhello-release %s\n' "$version" >>"$dir/app"
  chmod 755 "$dir/app"
  echo "$version" >"$dir/VERSION"
done
install -d -m 755 /opt/hello/releases/1.2.0
install -m 755 files/app-1.2.0.py /opt/hello/releases/1.2.0/app
echo 1.2.0 >/opt/hello/releases/1.2.0/VERSION
# The checksums let the check say so when a release was changed (for example 1.2.0 "fixed").
sha256sum /opt/hello/releases/*/app >"$STATE/releases.sha256"
chmod 600 "$STATE/releases.sha256"

ln -s /opt/hello/releases/1.0.0 /opt/hello/current

install -m 644 files/hello.service /etc/systemd/system/hello.service
systemctl daemon-reload
systemctl enable hello.service
systemctl restart hello.service

for _ in $(seq 30); do
  pid=$(systemctl show -p MainPID --value hello.service)
  if curl -fs -m 2 http://127.0.0.1:8080/health | grep -q UP \
    && tail -c 64 "/proc/$pid/exe" 2>/dev/null | grep -aq 'hello-release 1.0.0'; then
    echo "Lab ready on web1: hello 1.0.0 runs from /opt/hello/current, no deploy script yet."
    exit 0
  fi
  sleep 1
done
echo "hello.service does not answer on :8080." >&2
systemctl status hello.service --no-pager >&2 || true
exit 1
