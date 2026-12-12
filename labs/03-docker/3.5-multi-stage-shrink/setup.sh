#!/usr/bin/env bash
# Lab 3.5 (docker): the shop's source (apps-v0.3.0, D30) in ~/shop-src with a one-stage
# Dockerfile.fat, and a random build ID in its static files: only an image built from this source
# serves it (D31). Safe to run more than once: Docker goes back to its clean state first.
set -euo pipefail
# shellcheck source=/dev/null
source /opt/devlab/lib/docker.sh
# shellcheck source=/dev/null
source /opt/devlab/lib/apps.sh

LAB=3.5-multi-stage-shrink
HOME_DIR=/home/learner
A=/var/lib/devlab/$LAB

devlab_docker_reset

rm -rf "$HOME_DIR/shop-src" "$HOME_DIR/answers"
devlab_fetch_shop_src "$HOME_DIR/shop-src"
install -m 644 files/Dockerfile.fat "$HOME_DIR/shop-src/Dockerfile.fat"

# `head` closes the pipe early (SIGPIPE for `tr`); `|| true` keeps pipefail from failing setup.
build_id=$(tr -dc 'a-z0-9' </dev/urandom | head -c 16 || true)
install -d -m 755 "$HOME_DIR/shop-src/src/main/resources/static"
printf 'build %s\n' "$build_id" >"$HOME_DIR/shop-src/src/main/resources/static/build-id.txt"
rm -rf "$A"
install -d -m 700 "$A"
printf 'build %s\n' "$build_id" >"$A/build-id"
chmod 600 "$A/build-id"

install -d -m 755 "$HOME_DIR/answers"
chown -R learner:learner "$HOME_DIR/shop-src" "$HOME_DIR/answers"

echo "Lab ready: shop source in ~/shop-src with Dockerfile.fat, empty ~/answers."
