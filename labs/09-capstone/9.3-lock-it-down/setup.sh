#!/usr/bin/env bash
# Lab 9.3 (cap): the platform and the shop as lab 9.2 leaves them: live on plain HTTP, every pod reaches
# every pod, and all pages of the shop are open. The clones are ~/infra and ~/shop. ~/practice is for the
# tutorial. Passwords, keys and tokens are new at every setup. Safe to run more than once.
set -euo pipefail
# shellcheck source=/dev/null
source /opt/devlab/lib/capstone.sh

# What an interrupted check wanted to put back belongs to the old cluster.
rm -rf /var/lib/devlab/9.3-lock-it-down
devlab_cap_reset
echo "Building the platform of lab 9.1 and the pipeline of lab 9.2 (a few minutes)..."
devlab_cap_with_pipeline

devlab_k8s_learner_files practice office.yaml closed.yaml way-dns.yaml way-tea.yaml door.yaml
echo "Lab ready: the shop is live on http://$DEVLAB_CAP_SHOP_NAME, and there is no wall anywhere."
