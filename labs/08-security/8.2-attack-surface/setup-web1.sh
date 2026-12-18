#!/usr/bin/env bash
# Lab 8.2 (web1): go-hello on port 8080 for lb (the one service web1 is for), plus four leftovers on
# random ports, each listening on every address:
#   - Redis without a password (Ubuntu's redis-server, its config edited "for a quick test"),
#   - a staging copy of the shop with every Actuator endpoint (shop-staging.service), which also
#     has a Java debug port (JDWP),
#   - python3 -m http.server sharing a folder of backups (share-backups.service).
# No fail2ban. The ports go to /var/lib/devlab/8.2-attack-surface/ports (root only) for the check.
# Safe to run more than once: fail2ban, the leftovers and the learner's answers from an earlier
# attempt are removed and planted again on new ports.
set -euo pipefail
# shellcheck source=/dev/null
source /opt/devlab/lib/shop.sh
# shellcheck source=/dev/null
source /opt/devlab/lib/apps.sh

LAB=8.2-attack-surface
STATE=/var/lib/devlab/$LAB

# --- leftovers of an earlier attempt -------------------------------------------------------------
if dpkg -s fail2ban >/dev/null 2>&1; then
  echo "Removing fail2ban left from an earlier attempt..."
  systemctl stop fail2ban >/dev/null 2>&1 || true
  DEBIAN_FRONTEND=noninteractive apt-get purge -y -q -o DPkg::Lock::Timeout=300 fail2ban
fi
rm -rf /etc/fail2ban /var/lib/fail2ban
nft delete table inet f2b-table >/dev/null 2>&1 || true
for unit in shop-staging share-backups; do
  systemctl disable --now "$unit" >/dev/null 2>&1 || true
  systemctl unmask "$unit" >/dev/null 2>&1 || true
  rm -rf "/etc/systemd/system/$unit.service" "/etc/systemd/system/$unit.service.d"
done
systemctl unmask redis-server >/dev/null 2>&1 || true
rm -rf /etc/systemd/system/redis-server.service.d
systemctl daemon-reload
ufw --force reset >/dev/null
ufw disable >/dev/null
rm -rf "$STATE" /home/learner/answers
install -d -m 700 "$STATE"
install -d -o learner -g learner -m 755 /home/learner/answers

# --- go-hello for lb ------------------------------------------------------------------------------
devlab_install_go_hello
devlab_go_hello_unit
systemctl enable go-hello >/dev/null 2>&1
systemctl restart go-hello

# --- four random ports, none in use ---------------------------------------------------------------
PORTS=()
while [ "${#PORTS[@]}" -lt 4 ]; do
  p=$((10000 + RANDOM % 22000))
  [[ " ${PORTS[*]} " == *" $p "* ]] && continue
  ss -ltnuH "sport = :$p" | grep -q . && continue
  PORTS+=("$p")
done
REDIS_PORT=${PORTS[0]} HTTP_PORT=${PORTS[1]} DEBUG_PORT=${PORTS[2]} SHARE_PORT=${PORTS[3]}
cat >"$STATE/ports" <<EOF
redis $REDIS_PORT
actuator $HTTP_PORT
jdwp $DEBUG_PORT
http.server $SHARE_PORT
EOF
chmod 600 "$STATE/ports"

# --- Redis, open to everyone ----------------------------------------------------------------------
echo "Installing Redis..."
devlab_apt_install redis-server
# Ubuntu's own file, kept once, so a second setup starts from it again.
CONF=/etc/redis/redis.conf
ORIG=/var/cache/devlab/redis.conf.orig
install -d -m 755 /var/cache/devlab
[ -f "$ORIG" ] || cp -p "$CONF" "$ORIG"
cp -p "$ORIG" "$CONF"
# "For a quick test from the laptop": every address, no protected mode, another port.
sed -i "s/^bind .*/bind * -::*/; s/^protected-mode .*/protected-mode no/; s/^port .*/port $REDIS_PORT/" "$CONF"
systemctl enable redis-server >/dev/null 2>&1
systemctl restart redis-server

# --- the shop's staging copy ----------------------------------------------------------------------
devlab_install_shop
sed "s/@HTTP_PORT@/$HTTP_PORT/g; s/@DEBUG_PORT@/$DEBUG_PORT/g" files/shop-staging.service \
  >/etc/systemd/system/shop-staging.service

# --- the backup share -----------------------------------------------------------------------------
install -d -m 755 /srv/backups
gzip -9n >/srv/backups/shop-db-2026-11-30.sql.gz <<'EOF'
-- PostgreSQL database dump (shop), 2026-11-30
CREATE TABLE customers (id bigint PRIMARY KEY, name text, email text);
COPY customers (id, name, email) FROM stdin;
1	Dilnoza Karimova	dilnoza@example.com
2	Jasur Toshmatov	jasur@example.com
\.
EOF
cat >/srv/backups/shop.env.bak <<'EOF'
DB_URL=jdbc:postgresql://db:5432/shop
DB_USER=shop
DB_PASSWORD=pear-orbit-31
EOF
chmod 644 /srv/backups/*
sed "s/@SHARE_PORT@/$SHARE_PORT/g" files/share-backups.service >/etc/systemd/system/share-backups.service

systemctl daemon-reload
systemctl enable shop-staging share-backups >/dev/null 2>&1
systemctl restart shop-staging share-backups

# --- all up? --------------------------------------------------------------------------------------
echo "Waiting for the leftovers to listen..."
for _ in $(seq 180); do
  n=0
  for p in "${PORTS[@]}"; do
    ss -ltnH "sport = :$p" | grep -Eq '(\*|0\.0\.0\.0|\[::\]):' && n=$((n + 1))
  done
  [ "$n" = 4 ] && break
  sleep 1
done
if [ "$n" != 4 ]; then
  echo "Only $n of the 4 leftovers listen on every address." >&2
  exit 1
fi
if ! curl -fs -m 5 "http://127.0.0.1:$HTTP_PORT/actuator/env" >/dev/null; then
  echo "The shop's staging copy doesn't show /actuator/env on port $HTTP_PORT (journalctl -u shop-staging)." >&2
  exit 1
fi
echo "web1: go-hello on 8080, and some things that shouldn't be there."
