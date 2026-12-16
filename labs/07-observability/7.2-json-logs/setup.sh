#!/usr/bin/env bash
# Lab 7.2 (mon): shop behind nginx with customers; shop logs plain text without requests. One customer
# orders a product that doesn't exist, others follow an old link. ~/practice/tea.log is for the
# tutorial. Safe to run more than once.
set -euo pipefail
# shellcheck source=/dev/null
source /opt/devlab/lib/mon.sh

STATE=/var/lib/devlab/7.2-json-logs
install -d -m 700 "$STATE"

devlab_mon_reset

order=$((RANDOM % 400 + 100)) link=$((RANDOM % 400 + 500))
printf '%s\n' "$order" >"$STATE/product"
printf 'BROKEN_ORDER=%s\nBROKEN_LINK=%s\n' "$order" "$link" >/etc/default/customers
chmod 600 /etc/default/customers
devlab_mon_start customers

install -d -o learner -g learner -m 755 /home/learner/practice
install -o learner -g learner -m 644 files/tea.log /home/learner/practice/tea.log

echo "Lab ready: the shop is busy, and one customer is angry."
