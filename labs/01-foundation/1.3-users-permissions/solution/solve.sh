#!/usr/bin/env bash
set -euo pipefail

groupadd devteam
useradd -m -s /bin/bash -G devteam alice
useradd -m -s /bin/bash -G devteam bob
mkdir -p /srv/team
chown root:devteam /srv/team
chmod 2770 /srv/team
