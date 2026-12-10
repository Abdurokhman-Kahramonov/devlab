#!/usr/bin/env bash
# Lab 2.12 solution on lb: the half-done edit had a missing semicolon and pointed the upstream at
# a port where nothing listens. Put both right, test, start nginx.
set -euo pipefail
SITE=/etc/nginx/sites-available/shop
sed -i 's/^\( *proxy_read_timeout 30s\)$/\1;/; s/server web1:8008;/server web1:8080;/' "$SITE"
nginx -t
systemctl restart nginx
cat >/home/learner/postmortem.md <<'NOTE'
# Shop down, 03:00
- lb: half-done nginx edit (missing `;`, upstream on port 8008): nginx -t, fixed, restarted.
- web1: MemoryMax=64M drop-in killed the JVM at every start: removed it.
- db: listen_addresses back to localhost: set it to '*' again, restarted PostgreSQL.
NOTE
chown learner:learner /home/learner/postmortem.md
