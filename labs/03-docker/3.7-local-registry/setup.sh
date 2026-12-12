#!/usr/bin/env bash
# Lab 3.7 (docker): shop:1.0 already built (3.2's answer, from the released jar), no registry.
# Safe to run more than once: Docker goes back to its clean state first.
set -euo pipefail
# shellcheck source=/dev/null
source /opt/devlab/lib/docker.sh
# shellcheck source=/dev/null
source /opt/devlab/lib/shop.sh

HOME_DIR=/home/learner
CACHED_JAR=/var/cache/devlab/shop-$DEVLAB_SHOP_VERSION.jar

devlab_docker_reset

install -d -m 755 /var/cache/devlab
devlab_fetch_shop_jar "$CACHED_JAR"

ctx=$(mktemp -d)
trap 'rm -rf "$ctx"' EXIT
install -m 644 files/Dockerfile "$ctx/Dockerfile"
install -m 644 "$CACHED_JAR" "$ctx/shop.jar"
docker build -q -t shop:1.0 "$ctx" >/dev/null

rm -rf "$HOME_DIR/answers"
install -d -o learner -g learner -m 755 "$HOME_DIR/answers"

echo "Lab ready: shop:1.0 built ($(docker image inspect -f '{{.Id}}' shop:1.0 | cut -c1-19)…), no registry, empty ~/answers."
