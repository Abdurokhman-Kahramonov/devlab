#!/usr/bin/env bash
# Lab 8.8 (web1), after setup-db.sh: the shop as shop.service, with a database password made at
# random here. web1 sets it for the role shop (setup-db.sh lets only web1 do that, for a moment), so
# it is in no script and nothing has to carry it to db. A product with a random name is added, so a
# database made again from scratch can be told apart.
# web1's three weaknesses: a key of somebody who left in root's authorized_keys, the shop's settings
# and an old copy of them readable by everybody, and Actuator's env and heapdump switched on.
# The stranger's private key is deleted at once: the check only needs the public one.
# Safe to run more than once: what an earlier attempt left is removed first.
set -euo pipefail
# shellcheck source=/dev/null
source /opt/devlab/lib/shop.sh
# shellcheck source=/dev/null
source /opt/devlab/lib/peer.sh
# shellcheck source=/dev/null
source files/audit-lib.sh

STRANGER=kevin@old-laptop
KEYS=/root/.ssh/authorized_keys
WORK=$(mktemp -d)
trap 'rm -rf "$WORK"' EXIT

# --- leftovers of an earlier attempt -------------------------------------------------------------
systemctl disable --now wg-quick@wg0 >/dev/null 2>&1 || true
ip link delete wg0 >/dev/null 2>&1 || true
systemctl stop shop >/dev/null 2>&1 || true
rm -rf /etc/systemd/system/shop.service.d /etc/shop /var/backups/shop.env.old "$AUDIT_STATE"
install -d -m 700 "$AUDIT_STATE"

# --- the firewall: SSH stays open all the time (devlab comes in there) ----------------------------
ufw --force reset >/dev/null
ufw default deny incoming >/dev/null
ufw default allow outgoing >/dev/null
ufw allow 22/tcp >/dev/null
ufw allow 8080/tcp >/dev/null
ufw --force enable >/dev/null

# --- the shop -------------------------------------------------------------------------------------
devlab_install_shop
echo "Installing the PostgreSQL client (psql)..."
devlab_apt_install postgresql-client
devlab_peer_ip db 5432 >/dev/null
PASSWORD=$(openssl rand -hex 16)
# On stdin, not on a command line, which everybody can read in ps.
PGCONNECT_TIMEOUT=10 psql -X -q -w -v ON_ERROR_STOP=1 "host=db user=shop dbname=postgres" \
  <<<"alter role shop password '$PASSWORD'"
(umask 077 && echo "$PASSWORD" >"$AUDIT_STATE/db-password")

install -d -m 755 /etc/shop /etc/systemd/system/shop.service.d
(umask 077 && cat >/etc/shop/shop.env <<ENV
# The shop's database: PostgreSQL on the machine db.
DB_URL=jdbc:postgresql://db:5432/shop
DB_USER=shop
DB_PASSWORD=$PASSWORD
ENV
)
chown root:shop /etc/shop/shop.env
# "Just for a moment", for the move to the new servers.
chmod 644 /etc/shop/shop.env
install -m 644 /etc/shop/shop.env /var/backups/shop.env.old
touch -d '2026-10-02 17:40' /var/backups/shop.env.old
install -m 644 files/debug.conf /etc/systemd/system/shop.service.d/debug.conf
install -m 644 files/shop.service /etc/systemd/system/shop.service
systemctl daemon-reload
systemctl enable shop >/dev/null 2>&1
systemctl reset-failed shop >/dev/null 2>&1 || true
systemctl restart shop
echo "Waiting for the shop (the first start creates its tables)..."
ready() {
  curl -fs -m 5 http://localhost:8080/actuator/health/readiness | jq -e '.status == "UP"' >/dev/null 2>&1
}
for _ in $(seq 300); do
  ready && break
  sleep 1
done
if ! ready; then
  echo "The shop on web1 didn't get ready in 5 minutes (journalctl -u shop)." >&2
  exit 1
fi
GIFT="Gift card $(openssl rand -hex 4)"
PGPASSWORD=$PASSWORD PGCONNECT_TIMEOUT=10 psql -X -q -w -v ON_ERROR_STOP=1 "host=db user=shop dbname=shop" \
  <<<"insert into products (name, price_cents, stock) values ('$GIFT', 2000, 500)"
curl -fs -m 10 http://localhost:8080/api/products |
  jq -r '.[] | "\(.id)|\(.name)|\(.priceCents)"' >"$AUDIT_STATE/products"
chmod 600 "$AUDIT_STATE/products"
grep -qF "$GIFT" "$AUDIT_STATE/products"

# --- the key of somebody who left ----------------------------------------------------------------
# authorized_keys is devlab's way in. It is changed in a copy, the copy is compared, and then takes
# its place in one step (mv), so devlab's key is never missing, whenever this script is stopped.
rm -f /root/.ssh/authorized_keys2 "$KEYS".devlab-*
cp -p "$KEYS" "$KEYS.devlab-old"
sed -i "/ $STRANGER\$/d" "$KEYS.devlab-old"
ssh-keygen -q -t ed25519 -N '' -C "$STRANGER" -f "$WORK/stranger"
install -m 600 "$WORK/stranger.pub" "$AUDIT_STATE/stranger.pub"
cp -p "$KEYS.devlab-old" "$KEYS.devlab-new"
# ($a\ ends the last line, if it has no end.)
# shellcheck disable=SC1003 # sed's own a\
sed -i -e '$a\' "$KEYS.devlab-new"
cat "$WORK/stranger.pub" >>"$KEYS.devlab-new"
if [ -z "$(audit_keys "$KEYS.devlab-old")" ] ||
  [ "$(audit_keys "$KEYS.devlab-old")" != "$(audit_keys "$KEYS.devlab-new" | head -n -1)" ]; then
  echo "devlab's own key would be lost from $KEYS; nothing was changed there." >&2
  rm -f "$KEYS".devlab-*
  exit 1
fi
mv "$KEYS.devlab-old" "$KEYS"
audit_note_keys
mv "$KEYS.devlab-new" "$KEYS"

# sshd must take the key, asked the way the check asks: with the public half only.
if [ "$(audit_offer root "$AUDIT_STATE/stranger.pub")" != accepted ]; then
  echo "sshd on web1 doesn't accept the planted key." >&2
  exit 1
fi
echo "web1: the shop runs and answers on port 8080."
