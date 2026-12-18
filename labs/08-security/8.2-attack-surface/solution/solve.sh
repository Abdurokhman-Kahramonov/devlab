#!/usr/bin/env bash
# Lab 8.2 solution on lb: the scan a learner starts with (all ports, with versions), sent only to
# web1's address when it is web1's (devlab_peer_ip). solve-web1.sh does the rest; it reads the
# ports from setup's notes on web1 instead of from this scan.
set -euo pipefail
# shellcheck source=/dev/null
source /opt/devlab/lib/peer.sh
WEB1=$(devlab_peer_ip web1)
nmap -Pn -n -p- -T4 -sV --open "$WEB1"
