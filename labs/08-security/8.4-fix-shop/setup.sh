#!/usr/bin/env bash
# Lab 8.4 (sec): the shop's source of apps-v0.6.0 with files/vulnerable-shop.patch (D62: a search that
# builds SQL from text, every Actuator endpoint open, stack traces in errors), built here offline and
# run behind nginx with PostgreSQL. Everything listens on 127.0.0.1 only. Random per setup: the
# token in the table staff_notes, the database password that leaks, and a build ID in the shop's static
# files (only a jar built from ~/shop-src serves it, as in 3.5). Safe to run more than once:
# devlab_sec_reset puts the VM back first, and the database is made again.
set -euo pipefail
# shellcheck source=/dev/null
source /opt/devlab/lib/sec.sh

LAB=8.4-fix-shop
STATE=/var/lib/devlab/$LAB
SRC=/home/learner/shop-src

devlab_sec_reset
rm -rf "$STATE"
install -d -m 700 "$STATE"
TOKEN=$(openssl rand -hex 12)
PASSWORD=$(openssl rand -hex 12)
BUILD_ID=$(openssl rand -hex 8)

echo "Building the shop from its source (offline, up to a minute)..."
devlab_sec_shop_src "$SRC"
patch -s -p1 -d "$SRC" <files/vulnerable-shop.patch
install -d -m 755 "$SRC/src/main/resources/static"
printf 'build %s\n' "$BUILD_ID" >"$SRC/src/main/resources/static/build-id.txt"
chown -R learner:learner "$SRC"
devlab_sec_build "$SRC" learner

echo "Starting PostgreSQL and the shop..."
# A wrong password that works means that pg_hba.conf was changed (or the server is gone): then a
# fresh PostgreSQL, from the VM's package cache.
systemctl enable --now --quiet postgresql || true
if ! devlab_pg_wait 60 ||
  PGPASSWORD=$(openssl rand -hex 8) psql -X -q -h 127.0.0.1 -U postgres -c 'select 1' >/dev/null 2>&1; then
  devlab_pg_purge
  devlab_pg_install
fi
devlab_pg_sql 'drop database if exists shop with (force)'
devlab_pg_sql 'drop role if exists shop'
devlab_pg_sql "create role shop login password '$PASSWORD'"
devlab_pg_sql 'create database shop owner shop'

id shop &>/dev/null ||
  useradd --system --no-create-home --home-dir /opt/shop --shell /usr/sbin/nologin shop
install -d -m 755 /opt/shop
install -m 644 "$SRC/target/shop.jar" /opt/shop/shop.jar
install -d -o root -g shop -m 750 /etc/shop
(umask 077 && cat >/etc/shop/shop.env <<ENV
SERVER_ADDRESS=127.0.0.1
DB_URL=jdbc:postgresql://127.0.0.1:5432/shop
DB_USER=shop
DB_PASSWORD=$PASSWORD
LOG_FORMAT=plain
ENV
)
chown root:shop /etc/shop/shop.env
chmod 640 /etc/shop/shop.env
install -m 644 files/shop.service /etc/systemd/system/shop.service
systemctl daemon-reload
systemctl enable --quiet shop
systemctl reset-failed shop >/dev/null 2>&1 || true
systemctl restart shop
if ! devlab_wait_shop 120; then
  echo "devlab: the shop doesn't answer:" >&2
  journalctl -u shop -n 30 --no-pager >&2
  exit 1
fi

# The shop has made its tables (Flyway). Three products whose names break fixes that only filter
# text (a quote, SQL words, --), and the staff's notes with the token.
devlab_pg_sql -d shop "insert into products (name, price_cents, stock) values
  ('Captain''s mug', 1400, 20), ('Union Jack towel', 1900, 15),
  ('Select blend coffee -- dark roast', 1100, 40)"
devlab_pg_sql -d shop "insert into staff_notes (author, note) values
  ('Dilnoza', 'The coffee supplier delivers on Tuesdays now.'),
  ('Marek', 'Supplier portal, until the new login works: token $TOKEN'),
  ('Dilnoza', 'Count the rubber ducks again, ten is too few.')"

install -m 644 files/shop.nginx.conf /etc/nginx/sites-available/shop
ln -sf /etc/nginx/sites-available/shop /etc/nginx/sites-enabled/shop
nginx -t -q
systemctl enable --quiet nginx
systemctl restart nginx

(umask 077
  printf '%s\n' "$TOKEN" >"$STATE/token"
  printf '%s\n' "$PASSWORD" >"$STATE/password"
  printf 'build %s\n' "$BUILD_ID" >"$STATE/build-id")

# The holes must be there, or the lab makes no sense.
curl -fs -m 20 --get --data-urlencode "q=' union select id, note, 0, 0 from staff_notes --" \
  http://sec/api/products/search | grep -q "$TOKEN"
curl -fs -m 20 http://sec/actuator/env | grep -q "$PASSWORD"
echo "The shop runs at http://sec (only inside sec); its source is in ~/shop-src."
