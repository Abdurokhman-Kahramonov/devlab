#!/usr/bin/env bash
# Lab 4.2 (k8s): a clean cluster and an empty ~/k8s; hello:1.0 is in the VM's registry.
# Safe to run more than once.
set -euo pipefail
# shellcheck source=/dev/null
source /opt/devlab/lib/k8s.sh

devlab_k8s_reset

echo "Lab ready: a clean three-node cluster and an empty ~/k8s."
