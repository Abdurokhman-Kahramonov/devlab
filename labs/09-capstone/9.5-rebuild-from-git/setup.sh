#!/usr/bin/env bash
# Lab 9.5 (cap): everything as lab 9.4 leaves it, but one way through the walls was never in the code. The shop gets some orders
# and a backup, and then the cluster is gone: a new, empty one is there. The state is still locked by an apply that died.
# ~/practice is for the tutorial. Passwords, keys, tokens and orders are new at every setup. Safe to run more than once.
set -euo pipefail
# shellcheck source=/dev/null
source /opt/devlab/lib/capstone.sh

# Also takes away what a killed check of 9.2 to 9.5 has left, before anything new is there.
devlab_cap_reset
rm -rf /var/lib/devlab/9.5-rebuild-from-git
echo "Building the end of lab 9.4: the platform, the shop, the walls, the alerts (some minutes)..."
devlab_cap_rebuild_start

devlab_k8s_learner_files practice bakery.tf state.tf dead-lock.json
echo "Lab ready: the cluster is new and empty. Both repositories are in Gitea, and last night's backup is in ~/backup."
