#!/usr/bin/env bash
# Lab 9.2 (cap): the platform as lab 9.1 leaves it (namespaces, limits, the login deployer), and the
# repository acme/shop with a pipeline that only tests; the learner's clone is ~/shop, and the database's
# password and the pipeline's age key are in ~/secrets. ~/practice is for the tutorial. Password, keys and
# tokens are new at every setup. Safe to run more than once.
set -euo pipefail
# shellcheck source=/dev/null
source /opt/devlab/lib/capstone.sh

devlab_cap_reset
echo "Building the platform of lab 9.1..."
devlab_cap_with_infra
devlab_cap_pipeline_start

devlab_k8s_learner_files practice kiosk.yaml gates.sh
echo "Lab ready: ~/shop is a clone of acme/shop, and its pipeline tests every push, but delivers nothing."
