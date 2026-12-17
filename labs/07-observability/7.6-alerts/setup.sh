#!/usr/bin/env bash
# Lab 7.6 (mon): Prometheus watches the server and shop (end of 7.4), without rules; Alertmanager runs
# and throws everything away; the pager waits for messages. Safe to run more than once.
set -euo pipefail
# shellcheck source=/dev/null
source /opt/devlab/lib/mon.sh

devlab_mon_reset
devlab_mon_with_json
devlab_mon_with_metrics
devlab_mon_start alertmanager pager customers

echo "Lab ready: everything is measured, and nobody is told."
