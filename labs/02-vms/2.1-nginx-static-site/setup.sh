#!/usr/bin/env bash
# Lab 2.1 (web1): the site's sources in ~/site-src, nginx not installed (it is in the apt cache, so
# the learner's `apt install nginx` is fast). Safe to run more than once.
set -euo pipefail

LAB=2.1-nginx-static-site
ANSWERS=/var/lib/devlab/$LAB

# Start/Reset restore the clean snapshot first, so nginx is normally absent; this only matters when
# setup runs again on a VM where nginx was already installed.
if dpkg -s nginx-common >/dev/null 2>&1; then
  echo "Removing nginx left from an earlier attempt..."
  DEBIAN_FRONTEND=noninteractive apt-get purge -y -q -o DPkg::Lock::Timeout=300 --autoremove \
    nginx nginx-common
  rm -rf /etc/nginx /var/www/html
fi
rm -rf /var/www/acme

# The designer's files, owned by the learner.
rm -rf /home/learner/site-src
install -d -o learner -g learner -m 755 /home/learner/site-src
install -o learner -g learner -m 644 files/site-src/* /home/learner/site-src/

# A pristine copy for the check, in case the learner edits ~/site-src.
rm -rf "$ANSWERS"
install -d -m 700 "$ANSWERS" "$ANSWERS/src"
install -m 600 files/site-src/* "$ANSWERS/src/"

echo "Lab ready: $(find /home/learner/site-src -type f | wc -l) files in ~/site-src, nginx is not installed."
