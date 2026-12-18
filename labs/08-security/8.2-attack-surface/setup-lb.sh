#!/usr/bin/env bash
# Lab 8.2 (lb): nmap, from the package cache, and a first look from outside: web1 must show more
# open ports than the two it is for (setup on web1 planted four). The scan goes only to web1's
# address, and only when it is web1's (devlab_peer_ip). Safe to run more than once.
set -euo pipefail
# shellcheck source=/dev/null
source /opt/devlab/lib/apt.sh
# shellcheck source=/dev/null
source /opt/devlab/lib/peer.sh

echo "Installing nmap..."
devlab_apt_install nmap
WEB1=$(devlab_peer_ip web1)
OPEN=$(nmap -Pn -n -p- -T4 --min-rate 3000 --max-retries 1 --open -oG - "$WEB1" 2>/dev/null | grep -o '[0-9]*/open/tcp' | wc -l)
if [ "$OPEN" -lt 6 ]; then
  echo "From lb, $OPEN TCP ports of web1 are open; expected 6 (22, 8080 and the 4 leftovers)." >&2
  exit 1
fi
echo "lb: nmap is ready. web1 has $OPEN open TCP ports."
