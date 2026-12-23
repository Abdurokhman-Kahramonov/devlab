#!/usr/bin/env bash
# Lab 9.4: the reference configuration of vm-lib/capstone.sh, from which lab 9.5 is rebuilt. It is the solution
# here too, so this lab's check also tests what 9.5 starts from.
set -euo pipefail
# shellcheck source=/dev/null
source /opt/devlab/lib/capstone.sh
devlab_cap_monitoring_finish
