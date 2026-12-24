#!/usr/bin/env bash
# Lab 9.2: the reference pipeline of vm-lib/capstone.sh, on which the setups of 9.3 to 9.5 build. It is the
# solution here too, so this lab's check also tests what the next labs start from.
set -euo pipefail
# shellcheck source=/dev/null
source /opt/devlab/lib/capstone.sh
devlab_cap_pipeline_finish
