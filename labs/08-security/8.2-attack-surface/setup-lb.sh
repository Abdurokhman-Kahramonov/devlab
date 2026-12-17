#!/usr/bin/env bash
# Lab 8.2 (lb): nmap, from the package cache, and a first look from outside: web1 must show more
# open ports than the two it is for (setup on web1 planted four). Safe to run more than once.
set -euo pipefail
# shellcheck source=/dev/null
source /opt/devlab/lib/apt.sh

echo "Installing nmap..."
devlab_apt_install nmap
OPEN=$(nmap -Pn -n -p- -T4 --min-rate 3000 --max-retries 1 --open -oG - web1 2>/dev/null | grep -o '[0-9]*/open/tcp' | wc -l)
if [ "$OPEN" -lt 6 ]; then
  echo "From lb, only $OPEN TCP ports of web1 are open; setup planted six." >&2
  exit 1
fi
echo "lb: nmap is ready. web1 has $OPEN open TCP ports."
