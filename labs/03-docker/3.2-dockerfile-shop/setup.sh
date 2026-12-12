#!/usr/bin/env bash
# Lab 3.2 (docker): the released shop.jar (apps-v0.1.0, D30) in ~/shop, nothing else. Safe to run
# more than once: Docker goes back to its clean state first.
set -euo pipefail
# shellcheck source=/dev/null
source /opt/devlab/lib/docker.sh
# shellcheck source=/dev/null
source /opt/devlab/lib/shop.sh

HOME_DIR=/home/learner
# Kept outside the learner's folder, so running setup again needs no download.
CACHED_JAR=/var/cache/devlab/shop-$DEVLAB_SHOP_VERSION.jar

devlab_docker_reset

install -d -m 755 /var/cache/devlab
devlab_fetch_shop_jar "$CACHED_JAR"

rm -rf "$HOME_DIR/shop"
install -d -o learner -g learner -m 755 "$HOME_DIR/shop"
install -o learner -g learner -m 644 "$CACHED_JAR" "$HOME_DIR/shop/shop.jar"

echo "Lab ready: ~/shop/shop.jar ($DEVLAB_SHOP_VERSION), no Dockerfile, no images but the base ones."
