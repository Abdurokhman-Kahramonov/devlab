#!/usr/bin/env bash
# Lab 1.3: charlie exists; alice, bob, devteam and /srv/team don't. Safe to run more than once.
set -euo pipefail

for u in alice bob; do
  if id "$u" &>/dev/null; then
    userdel -r "$u" 2>/dev/null || userdel "$u"
  fi
done
if getent group devteam >/dev/null; then
  groupdel devteam
fi
rm -rf /srv/team

if ! id charlie &>/dev/null; then
  useradd -m -s /bin/bash -c "Charlie (other team)" charlie
fi
echo "Lab ready: charlie exists, the rest is up to you."
