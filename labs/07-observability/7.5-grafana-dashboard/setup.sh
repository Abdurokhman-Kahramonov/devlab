#!/usr/bin/env bash
# Lab 7.5 (mon): Prometheus watches the server and shop (end of 7.4); Grafana runs, but knows nothing.
# Some customers follow a broken link, so there are 404s that don't count as errors of the shop.
# Safe to run more than once.
set -euo pipefail
# shellcheck source=/dev/null
source /opt/devlab/lib/mon.sh

devlab_mon_reset
devlab_mon_with_json
devlab_mon_with_metrics
echo "BROKEN_LINK=$((RANDOM % 800 + 100))" >/etc/default/customers
devlab_mon_start grafana-server customers

echo "Lab ready: Prometheus has the numbers, and Grafana is empty."
