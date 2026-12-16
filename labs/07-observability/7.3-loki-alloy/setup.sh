#!/usr/bin/env bash
# Lab 7.3 (mon): shop logs JSON (the end of 7.2), Loki runs and is empty, Alloy runs with an empty
# configuration. Some customers follow a link to a product that is gone. ~/practice is for the
# tutorial. Safe to run more than once.
set -euo pipefail
# shellcheck source=/dev/null
source /opt/devlab/lib/mon.sh

STATE=/var/lib/devlab/7.3-loki-alloy
install -d -m 700 "$STATE"

# The tutorial's own Alloy.
systemctl stop tea-alloy 2>/dev/null || true
devlab_mon_reset
devlab_mon_with_json

order=$((RANDOM % 400 + 100)) link=$((RANDOM % 400 + 500))
printf '%s\n' "$link" >"$STATE/missing"
printf 'BROKEN_ORDER=%s\nBROKEN_LINK=%s\n' "$order" "$link" >/etc/default/customers
chmod 600 /etc/default/customers
devlab_mon_start loki alloy customers

install -d -o learner -g learner -m 755 /home/learner/practice
install -o learner -g learner -m 644 files/tea.log files/tea.alloy /home/learner/practice/

echo "Lab ready: the shop is busy, Loki is empty, and Alloy has nothing to do."
