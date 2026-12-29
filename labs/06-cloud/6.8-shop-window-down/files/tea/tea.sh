#!/usr/bin/env bash
# The user data of the tea shop's server.
set -euo pipefail
echo "The kitchen is being set up."

cat >/usr/local/bin/tea <<'TEA'
#!/bin/bash
until s3get tea-recipes/today.env >/etc/tea.env; do sleep 5; done
APP_VERSION=$(sed -n 's/^TEA=//p' /etc/tea.env) PORT=8080 exec /opt/go-hello
TEA
chmod 755 /usr/local/bin/tea

cat >/etc/rc.local <<'RC'
#!/bin/bash
/usr/local/bin/tea >>/var/log/tea.log 2>&1 &
RC
chmod 755 /etc/rc.local
/etc/rc.local
echo "The kitchen is ready."
