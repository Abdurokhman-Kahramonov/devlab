#!/usr/bin/env bash
# Lab 8.2 solution on lb: the scan a learner starts with (all ports, with versions). solve-web1.sh
# does the rest; it reads the ports from setup's notes on web1 instead of from this scan.
set -euo pipefail
nmap -Pn -n -p- -T4 -sV --open web1
