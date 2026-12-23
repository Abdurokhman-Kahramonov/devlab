#!/usr/bin/env bash
# Lab 9.4 (cap): the platform and the shop as lab 9.3 leaves them, with walls and HTTPS. In acme/infra,
# Prometheus and Alertmanager run with files that say almost nothing, and the pager on the VM waits.
# ~/practice is for the tutorial. Passwords, keys and tokens are new at every setup. Safe to run more than once.
set -euo pipefail
# shellcheck source=/dev/null
source /opt/devlab/lib/capstone.sh

devlab_cap_reset
echo "Building the end of lab 9.3: the platform, the shop, the walls (some minutes)..."
devlab_cap_with_walls
echo "Starting Prometheus and Alertmanager..."
devlab_cap_monitoring_start

devlab_k8s_learner_files practice bakery.yaml oven-gone.yml oven-gone-test.yml bread.yml bread-test.yml
echo "Lab ready: the shop is live on https://$DEVLAB_CAP_SHOP_NAME, and nobody would hear if it wasn't."
