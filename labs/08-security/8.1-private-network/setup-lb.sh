#!/usr/bin/env bash
# Lab 8.1 (lb): plays another customer's machine on the provider's shared network. Nothing to set
# up; only a route that an interrupted check (check-lb.sh) may have left is removed.
set -euo pipefail
ip route delete 10.99.0.1/32 >/dev/null 2>&1 || true
echo "lb: ready (it plays a stranger on the same network)."
