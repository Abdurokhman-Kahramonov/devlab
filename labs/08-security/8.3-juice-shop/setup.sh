#!/usr/bin/env bash
# Lab 8.3 (sec): OWASP Juice Shop (D59) with a new random CTF key, so every flag it shows belongs to
# this setup only. The key is kept in /var/lib/devlab/8.3-juice-shop/ (root only), where the check
# reads it to work out the flags itself: nothing depends on Juice Shop's progress, which lives in its
# memory and is gone after a restart. Safe to run more than once: devlab_sec_reset puts the VM back
# first, and a new key makes the old flags worthless.
set -euo pipefail
# shellcheck source=/dev/null
source /opt/devlab/lib/sec.sh

LAB=8.3-juice-shop
STATE=/var/lib/devlab/$LAB
# The lab's five challenges, by their name in Juice Shop (GET /api/Challenges), which is also the
# text of their flag.
CHALLENGES=("Login Admin" "View Basket" "Confidential Document" "Password Strength" "Error Handling")

devlab_sec_reset
rm -rf "$STATE"
install -d -m 700 "$STATE"

echo "Starting Juice Shop with a new CTF key (up to a minute)..."
KEY=$(openssl rand -hex 16)
devlab_juice_start "$KEY"
(umask 077 && printf '%s\n' "$KEY" >"$STATE/key")

# The image is pinned, but a bump could rename a challenge: then the lab would ask for a flag that
# doesn't exist. Each one must be there, unsolved.
LIST=$(curl -fs -m 30 "$DEVLAB_JUICE_URL/api/Challenges")
for name in "${CHALLENGES[@]}"; do
  if ! jq -e --arg n "$name" '[.data[] | select(.name == $n and (.solved | not))] | length == 1' \
    <<<"$LIST" >/dev/null; then
    echo "devlab: Juice Shop has no unsolved challenge named '$name'; please report it." >&2
    exit 1
  fi
done
# Every challenge's name: the flags of the others are real too, so the check doesn't call them wrong.
jq -r '.data[].name' <<<"$LIST" >"$STATE/challenges"

# Once more from inside the container: no way out (D59). Takes a few seconds.
rc=0
# shellcheck disable=SC2119 # no other lab VMs here
devlab_juice_no_way_out >/dev/null || rc=$?
if [ "$rc" != 0 ]; then
  devlab_juice_stop
  echo "devlab: Juice Shop's container is not closed in (test result $rc); refusing to go on." >&2
  exit 1
fi

echo "Juice Shop is ready on port 3000 of sec (button Open Juice Shop, or http://sec:3000 inside)."
