#!/usr/bin/env bash
set -euo pipefail

# Snapshot first, then the risky change.
lvcreate -y -s -n before-upgrade -L 100M vgdata/app
upgrade-app || echo "(the upgrade failed, as expected)"
app-selfcheck || true

# Roll back: the origin must not be in use, or LVM delays the merge until its next activation.
umount /srv/app
lvconvert --merge vgdata/before-upgrade
mount /srv/app
app-selfcheck
lvs vgdata
