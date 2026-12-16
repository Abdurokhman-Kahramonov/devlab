#!/usr/bin/env bash
# Lab 7.4 (mon): Prometheus runs and watches only itself; node_exporter is a program without a
# service; shop is busy. Safe to run more than once.
set -euo pipefail
# shellcheck source=/dev/null
source /opt/devlab/lib/mon.sh

devlab_mon_reset
devlab_mon_with_json
devlab_mon_start prometheus customers

echo "Lab ready: the shop is busy, and Prometheus watches only itself."
