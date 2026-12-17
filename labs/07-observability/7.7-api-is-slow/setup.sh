#!/usr/bin/env bash
# Lab 7.7 (mon): everything from 7.3 to 7.6 is ready, and shop is slow for three reasons, each in a
# configuration file, so that a restart doesn't help. Two things look strange and are fine: a backup
# that keeps a CPU busy, and customers with an old link. Safe to run more than once.
set -euo pipefail
# shellcheck source=/dev/null
source /opt/devlab/lib/mon.sh

devlab_mon_reset
devlab_mon_with_json
devlab_mon_with_metrics

# What 7.3 to 7.6 end with, and a little more.
install -m 644 files/config.alloy /etc/alloy/config.alloy
install -m 644 files/rules.yml /etc/prometheus/rules/shop.yml
install -m 644 files/alertmanager.yml /etc/alertmanager/alertmanager.yml
cat >>/etc/prometheus/prometheus.yml <<'YAML'

rule_files:
  - /etc/prometheus/rules/*.yml

alerting:
  alertmanagers:
    - static_configs:
        - targets: ["127.0.0.1:19093"]
YAML
install -d -m 755 /etc/grafana/dashboards
install -m 644 files/datasources.yml /etc/grafana/provisioning/datasources/acme.yml
install -m 644 files/dashboards.yml /etc/grafana/provisioning/dashboards/acme.yml
install -m 644 files/shop.json files/server.json /etc/grafana/dashboards/

# 1. nginx also asks a second server, which was given back. Its network is a dummy that swallows
# everything, so a connection gets no answer at all, on every computer in the same way.
# (Not with networkctl: its reload also touches the real network, and would cut off this very setup.)
cat >/etc/systemd/system/devlab-shop2net.service <<'UNIT'
[Unit]
Description=devlab: a network without anybody in it (lab 7.7)
Before=nginx.service

[Service]
Type=oneshot
RemainAfterExit=yes
ExecStartPre=-/usr/sbin/ip link delete shop2net
ExecStart=/usr/sbin/ip link add shop2net type dummy
ExecStart=/usr/sbin/ip address add 192.0.2.1/24 dev shop2net
ExecStart=/usr/sbin/ip link set shop2net up
ExecStop=/usr/sbin/ip link delete shop2net

[Install]
WantedBy=multi-user.target
UNIT
systemctl daemon-reload
systemctl enable --quiet --now devlab-shop2net
sed -i -e 's#proxy_pass http://127.0.0.1:8080;#proxy_pass http://shop;\n        proxy_connect_timeout 2s;#' \
  -e 's#^server {#upstream shop {\n    server 127.0.0.1:8080 max_fails=0;\n    server 192.0.2.20:8080 max_fails=0;  \# shop2, rented for the Christmas sale\n}\n\nserver {#' \
  /etc/nginx/sites-available/shop
nginx -t
: >/var/log/nginx/error.log

# 2. Every order looks up a table with six million rows that has no index. PostgreSQL logs what is slow.
conf=$(ls -d /etc/postgresql/*/main/conf.d)
install -m 644 files/postgres.conf "$conf/devlab-slow.conf"
truncate -c -s 0 /var/log/postgresql/*.log
systemctl restart postgresql
devlab_pg_wait 60
echo "Filling the shop's database..."
(cd / && runuser -u postgres -- psql -X -q -v ON_ERROR_STOP=1 -d shop) <files/stock-log.sql
# Every order after this one has a line in stock_log. (The customers don't run yet.)
install -d -m 755 /var/lib/devlab/7.7-api-is-slow
devlab_pg_sql -d shop "select coalesce(max(id), 0) from orders" >/var/lib/devlab/7.7-api-is-slow/first-order

# 3. The "nightly" report runs every minute and locks the products.
install -m 755 files/nightly-report.sh /usr/local/bin/nightly-report
install -m 644 files/nightly-report.service files/nightly-report.timer /etc/systemd/system/

# Strange, but fine.
install -m 755 files/backup.sh /usr/local/bin/backup
install -m 644 files/backup.service /etc/systemd/system/
echo "BROKEN_LINK=$((RANDOM % 800 + 100))" >/etc/default/customers

systemctl daemon-reload
systemctl restart shop nginx
devlab_wait_shop 120
systemctl reload prometheus
devlab_mon_start loki alloy alertmanager pager grafana-server customers
systemctl enable --quiet --now backup.service nightly-report.timer

install -d -o learner -g learner -m 755 /home/learner/practice
install -o learner -g learner -m 644 files/door.log files/kitchen.log /home/learner/practice/

echo "Lab ready: everything is measured and logged, and customers complain that the shop is slow."
