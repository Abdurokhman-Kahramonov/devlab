#!/usr/bin/env bash
# Lab 2.3 (web1): name resolution as Ubuntu ships it (systemd-resolved, no drop-ins), so
# lab.internal names don't resolve yet. Safe to run more than once.
set -euo pipefail
# shellcheck source=/dev/null
source files/reset-resolver.sh

devlab_reset_resolver
devlab_reset_hosts_file

if getent hosts web1.lab.internal >/dev/null; then
  echo "web1.lab.internal still resolves on web1 after the reset." >&2
  exit 1
fi
echo "Lab ready on web1: lab.internal names don't resolve yet."
