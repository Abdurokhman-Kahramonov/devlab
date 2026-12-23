#!/usr/bin/env bash
# Lab 9.1 (cap): acme/infra with nothing but the provider in it, the learner's clone in ~/infra and the
# values for the state in ~/.config/infra.env; and the namespace `shop`, made by hand, with a ConfigMap
# that is in no repository. ~/practice is for the tutorial. Token, passphrase and the number in the
# ConfigMap are new at every setup. Safe to run more than once.
set -euo pipefail
# shellcheck source=/dev/null
source /opt/devlab/lib/capstone.sh

STATE=/var/lib/devlab/9.1-platform-as-code

rm -rf "$STATE"
devlab_cap_reset
devlab_cap_infra_start

# What the check compares with. The token and the passphrase stay here too: the learner may replace them,
# and the old ones must not be in Git either.
install -d -m 700 "$STATE"
(
  umask 077
  kubectl get namespace shop -o jsonpath='{.metadata.uid}' >"$STATE/uid"
  kubectl -n shop get configmap price-list -o jsonpath='{.data.price-list-id}' >"$STATE/price-list-id"
  sed -n 's/^export TF_HTTP_PASSWORD=//p' /home/learner/.config/infra.env >"$STATE/tokens"
  sed -n 's/^export TF_VAR_state_passphrase=//p' /home/learner/.config/infra.env >"$STATE/passphrases"
)

devlab_k8s_learner_files practice main.tf
devlab_k8s_learner_files practice/later wifi.tf state.tf kitchen.tf waiter.tf
echo "Lab ready: ~/infra is a clone of acme/infra, and the namespace shop is in no code yet."
