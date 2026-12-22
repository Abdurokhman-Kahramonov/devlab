#!/usr/bin/env bash
# Lab 8.8 (lb), last: nginx in front of the shop, nmap, and lb's own weakness, a "legacy" sshd
# drop-in that lets people log in with a password again (as in lab 2.11). Then a look from outside:
# the shop must work, and the weaknesses that show from lb must be there.
# Safe to run more than once.
set -euo pipefail
# shellcheck source=/dev/null
source /opt/devlab/lib/apt.sh
# shellcheck source=/dev/null
source /opt/devlab/lib/peer.sh
# shellcheck source=/dev/null
source files/audit-lib.sh

SITE=/etc/nginx/sites-available/shop
rm -rf "$AUDIT_STATE" /home/learner/audit.md
install -d -m 700 "$AUDIT_STATE"
audit_note_keys

# --- the firewall: SSH stays open all the time (devlab comes in there) ----------------------------
ufw --force reset >/dev/null
ufw default deny incoming >/dev/null
ufw default allow outgoing >/dev/null
ufw allow 22/tcp >/dev/null
ufw allow 80/tcp >/dev/null
ufw --force enable >/dev/null

# --- sshd -----------------------------------------------------------------------------------------
# The cloud image's drop-ins plus the legacy one. sshd restarts only when devlab gets in afterwards.
find /etc/ssh/sshd_config.d -maxdepth 1 -name '*.conf' \
  ! -name 50-cloud-init.conf ! -name 60-cloudimg-settings.conf -delete
install -m 644 files/10-legacy.conf /etc/ssh/sshd_config.d/10-legacy.conf
sshd -t
DEVLAB_IP=${SSH_CONNECTION:-127.0.0.1}
DEVLAB_IP=${DEVLAB_IP%% *}
if ! audit_root_key_login "$DEVLAB_IP"; then
  echo "With the sshd settings on lb, devlab couldn't log in any more; sshd was not restarted." >&2
  exit 1
fi
systemctl restart ssh

# --- nginx and nmap ------------------------------------------------------------------------------
if dpkg -s nginx-common >/dev/null 2>&1; then
  echo "Removing nginx left from an earlier attempt..."
  systemctl stop nginx >/dev/null 2>&1 || true
  DEBIAN_FRONTEND=noninteractive apt-get purge -y -q -o DPkg::Lock::Timeout=300 --autoremove \
    nginx nginx-common
  rm -rf /etc/nginx /var/www/html
fi
echo "Installing nginx and nmap..."
devlab_apt_install nginx nmap
install -m 644 files/shop-site.conf "$SITE"
rm -f /etc/nginx/sites-enabled/default
ln -sfn "$SITE" /etc/nginx/sites-enabled/shop
nginx -t
systemctl enable nginx >/dev/null 2>&1
systemctl restart nginx

# --- the look from outside -----------------------------------------------------------------------
PRODUCTS=
for _ in $(seq 30); do
  PRODUCTS=$(curl -fs -m 5 http://127.0.0.1/api/products || true)
  grep -q 'Gift card' <<<"$PRODUCTS" && break
  sleep 1
done
if ! grep -q 'Gift card' <<<"$PRODUCTS"; then
  echo "The shop's products don't come through nginx on lb (http://127.0.0.1/api/products)." >&2
  exit 1
fi
if ! curl -fs -m 20 http://127.0.0.1/actuator/env/DB_PASSWORD | grep -E '"value" *: *"[0-9a-f]{32}"' >/dev/null; then
  echo "/actuator/env doesn't show the password through lb." >&2
  exit 1
fi
# (Only its first bytes; curl then stops with an error, which is fine.)
DUMP=$({ curl -s -m 60 http://127.0.0.1/actuator/heapdump || true; } | head -c 12 | tr -d '\0')
if [ "$DUMP" != 'JAVA PROFILE' ]; then
  echo "/actuator/heapdump doesn't come through lb." >&2
  exit 1
fi
METHODS=$(audit_login_methods learner 127.0.0.1)
if [[ $METHODS != *password* ]]; then
  echo "sshd on lb offers '$METHODS'; expected password logins too." >&2
  exit 1
fi
DB=$(devlab_peer_ip db)
if ! nmap -Pn -n -p 5432 --open -oG - "$DB" 2>/dev/null | grep 5432/open/tcp >/dev/null; then
  echo "PostgreSQL on db doesn't answer lb." >&2
  exit 1
fi
echo "Lab ready: the shop works. How safe it is, is another question."
