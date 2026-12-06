#!/usr/bin/env bash
set -euo pipefail

ss -ltnp | grep ':9090 ' | sed -E 's/.*users:\(\("([^"]+)".*/\1/' > /home/learner/answers/port-9090.txt
chown learner:learner /home/learner/answers/port-9090.txt
ufw allow 22/tcp
ufw allow 8081/tcp
ufw default deny incoming
ufw --force enable
