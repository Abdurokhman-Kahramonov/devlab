#!/usr/bin/env bash
# Lab 3.4 (docker): ~/stack with the shop's Dockerfile and jar (3.2's answer), an nginx config whose
# proxy_pass still says CHANGE-ME, and a .env with a random database password. No compose.yaml.
# Safe to run more than once: Docker goes back to its clean state first.
set -euo pipefail
# shellcheck source=/dev/null
source /opt/devlab/lib/docker.sh
# shellcheck source=/dev/null
source /opt/devlab/lib/shop.sh

LAB=3.4-compose-stack
ANSWERS=/var/lib/devlab/$LAB
STACK=/home/learner/stack
CACHED_JAR=/var/cache/devlab/shop-$DEVLAB_SHOP_VERSION.jar

devlab_docker_reset

install -d -m 755 /var/cache/devlab
devlab_fetch_shop_jar "$CACHED_JAR"

rm -rf "$STACK" "$ANSWERS"
install -d -m 700 "$ANSWERS"
install -d -o learner -g learner -m 755 "$STACK" "$STACK/shop" "$STACK/nginx"
install -o learner -g learner -m 644 "$CACHED_JAR" "$STACK/shop/shop.jar"
install -o learner -g learner -m 644 files/Dockerfile "$STACK/shop/Dockerfile"
install -o learner -g learner -m 644 files/default.conf "$STACK/nginx/default.conf"
# `head` closes the pipe early (SIGPIPE for `tr`); under pipefail that would fail the assignment.
password=$(tr -dc 'A-Za-z0-9' </dev/urandom | head -c 24 || true)
printf 'DB_PASSWORD=%s\n' "$password" >"$STACK/.env"
chown learner:learner "$STACK/.env"
chmod 600 "$STACK/.env"
printf '%s\n' "$password" >"$ANSWERS/db-password"
chmod 600 "$ANSWERS/db-password"

echo "Lab ready: ~/stack with shop/, nginx/default.conf and .env; no compose.yaml yet."
