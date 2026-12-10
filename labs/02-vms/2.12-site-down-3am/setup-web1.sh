#!/usr/bin/env bash
# Lab 2.12 (web1), part 2 of the working stack: the shop as shop.service on port 8080 (every
# interface: lb reaches it over the network), using PostgreSQL on db. Its first start creates and
# fills the tables (Flyway); then two products are added that only this database has, so a database
# made again from scratch can be told apart. break-web1.sh breaks it later. Safe to run more than
# once.
set -euo pipefail
# shellcheck source=/dev/null
source /opt/devlab/lib/shop.sh

devlab_install_shop
echo "Installing the PostgreSQL client (psql)..."
devlab_apt_install postgresql-client

systemctl stop shop >/dev/null 2>&1 || true
install -d -o root -g shop -m 750 /etc/shop
install -o root -g shop -m 640 files/shop.env /etc/shop/shop.env
rm -rf /etc/systemd/system/shop.service.d
install -m 644 files/shop.service /etc/systemd/system/shop.service
systemctl daemon-reload
systemctl enable shop
systemctl reset-failed shop 2>/dev/null || true
systemctl restart shop
echo "Waiting for the shop (the first start creates its tables)..."
for _ in $(seq 300); do
  if curl -fs -m 5 http://localhost:8080/actuator/health/readiness | jq -e '.status == "UP"' >/dev/null; then
    break
  fi
  sleep 1
done
if ! curl -fsS -m 5 http://localhost:8080/actuator/health/readiness | jq -e '.status == "UP"' >/dev/null; then
  echo "The shop on web1 didn't get ready in 5 minutes (journalctl -u shop)." >&2
  exit 1
fi

# Products added after the shop went live (not in the shop's seed data).
(cd / && runuser -u nobody -- env -i PATH=/usr/bin:/bin PGPASSWORD=kettle-orbit-73 PGCONNECT_TIMEOUT=5 \
  psql -X -q -v ON_ERROR_STOP=1 "host=db user=shop dbname=shop" -c "
    insert into products (name, price_cents, stock)
    select v.name, v.price, v.stock
    from (values ('Night-shift thermos', 1800, 12), ('Pager holster', 900, 7)) as v(name, price, stock)
    where not exists (select 1 from products p where p.name = v.name)")
echo "web1: the shop runs and answers on port 8080."
