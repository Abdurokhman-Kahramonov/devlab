#!/usr/bin/env bash
# devlab helpers for the `mon` VM (Module 7), installed at /opt/devlab/lib/mon.sh: shop with
# PostgreSQL and nginx, customers who visit it all the time (D55), and the tools that watch it, as
# systemd services (D53): Prometheus, Alertmanager, node_exporter, Loki, Alloy, Grafana.
# vms/mon-cloud-init.yaml runs devlab_mon_provision once; everything is checked against a pinned
# SHA-256 and part of `clean`, installed but stopped. Lab setups call devlab_mon_reset and then start
# what the lab needs. Every step returns on failure by itself, so the helpers are safe in `if` / `||`.

# shellcheck source=/dev/null
source "$(dirname "${BASH_SOURCE[0]}")/shop.sh"
# shellcheck source=/dev/null
source "$(dirname "${BASH_SOURCE[0]}")/postgres.sh"
# shellcheck source=/dev/null
source "$(dirname "${BASH_SOURCE[0]}")/guard.sh"

# Pinned versions (2026-12-16). Bump by PR. Prometheus: the line with long-term support.
# shellcheck disable=SC2034 # read by name in devlab_mon_tools_into
{
  DEVLAB_PROMETHEUS_VERSION=3.13.7
  DEVLAB_PROMETHEUS_SHA256_amd64=69b8fa6c5edd912da5f5ad1d8a89520c325cd859a0838b30bf98621e593dac89
  DEVLAB_PROMETHEUS_SHA256_arm64=ae7a89897e666e98ccf7ebd92fad605a62d49123529d18ac1106fcdc326bbe92
  DEVLAB_ALERTMANAGER_VERSION=0.35.1
  DEVLAB_ALERTMANAGER_SHA256_amd64=626bb9ae4486e14044705a6d6a0394f2ad8e3bf40df918f18f15b3d3775aa069
  DEVLAB_ALERTMANAGER_SHA256_arm64=780c75de6941bcb31f2663679d190c9b62a714f5de5fb1e449213b4240e1279c
  DEVLAB_NODE_EXPORTER_VERSION=1.13.1
  DEVLAB_NODE_EXPORTER_SHA256_amd64=5c00c5234f1ee45900b25539a5a0ab82146a098c15c16a4ec3bc855b597a6477
  DEVLAB_NODE_EXPORTER_SHA256_arm64=96d82b3b261803f89815b325601cbbc58f49cd8265617bfde1527211934bdd48
  DEVLAB_LOKI_VERSION=3.7.11
  DEVLAB_LOKI_SHA256_amd64=85063c20203a7c1f24c2eaab3b057ae088a849118a1ee7828351785ce195af79
  DEVLAB_LOKI_SHA256_arm64=d298898ecc1452337db75a5eef71250a541d1d18b8277730ce5987920ec8d1e3
  DEVLAB_LOGCLI_SHA256_amd64=105e26da6cc476a204fc7f5e65d81f9f3b8e8da15ae58da14e2b45cc5514aae9
  DEVLAB_LOGCLI_SHA256_arm64=94b4126170dd99e48a6a141c551ccd26c3d4ffebd8afa450d9debd9818817cca
  DEVLAB_ALLOY_VERSION=1.23.0
  DEVLAB_ALLOY_SHA256_amd64=4f29754be839b01d336fc5cc1432a78f8e8c1dc6b827cc92d9f5adfcea5a7863
  DEVLAB_ALLOY_SHA256_arm64=82e611a85d32abc4976975c536e86ed9b0130d37474c760bb403f3122f039aeb
  DEVLAB_GRAFANA_VERSION=13.4.0
  DEVLAB_GRAFANA_BUILD=47910217634
  DEVLAB_GRAFANA_SHA256_amd64=9166bed5a2579e2f03d21b346b39aca4a5ea9ff622427f47f2442b6d751d887d
  DEVLAB_GRAFANA_SHA256_arm64=eb8eacf885c2a1748b6756631f7a5c40b28e1907f06ca768e762a35026fcdaae
}

# The learner's login for Grafana, not a secret: see DEVLAB_GITEA_LEARNER_PASSWORD in gitea.sh.
DEVLAB_GRAFANA_LEARNER_PASSWORD=learner-devlab
# Inside the VM; the browser uses the VM's address. Grafana, Prometheus and Alertmanager listen on
# 127.0.0.1:1<port>, behind devlab_guard (D57). Loki and Alloy only exist on 127.0.0.1.
DEVLAB_PROMETHEUS_URL=http://mon:9090
DEVLAB_ALERTMANAGER_URL=http://mon:9093
DEVLAB_GRAFANA_URL=http://mon:3000
DEVLAB_LOKI_URL=http://localhost:3100
export DEVLAB_PROMETHEUS_URL DEVLAB_ALERTMANAGER_URL DEVLAB_GRAFANA_URL DEVLAB_LOKI_URL

DEVLAB_MON_SERVICES=(customers alloy loki prometheus alertmanager pager grafana-server node_exporter)

# ---------------------------------------------------------------------------------------------
# Install

# devlab_mon_fetch <url> <sha256> <file>: a download, checked.
devlab_mon_fetch() {
  local url=$1 sha=$2 dest=$3
  echo "Downloading ${url##*/}..."
  curl -fsSL --proto '=https' --proto-redir '=https' --retry 5 --retry-all-errors \
    --connect-timeout 20 --speed-limit 5000 --speed-time 60 --max-time 1500 -o "$dest" "$url" || return 1
  if ! echo "$sha  $dest" | sha256sum -c --quiet - >/dev/null 2>&1; then
    echo "devlab: ${url##*/} does not match its pinned SHA-256; refusing it" >&2
    return 1
  fi
}

# devlab_mon_tools: the programs in /usr/local/bin, and Grafana from its package.
devlab_mon_tools() {
  local dir rc=0
  dir=$(mktemp -d) || return 1
  devlab_mon_tools_into "$dir" || rc=1
  rm -rf "${dir:?}"
  return "$rc"
}

devlab_mon_tools_into() {
  local dir=$1 github=https://github.com arch entry tool name repo version sha
  arch=$(dpkg --print-architecture) || return 1
  case "$arch" in
  amd64 | arm64) ;;
  *)
    echo "devlab: no monitoring tools for $arch" >&2
    return 1
    ;;
  esac
  for entry in prometheus:PROMETHEUS alertmanager:ALERTMANAGER node_exporter:NODE_EXPORTER; do
    IFS=: read -r tool name <<<"$entry"
    version="DEVLAB_${name}_VERSION" sha="DEVLAB_${name}_SHA256_$arch"
    devlab_mon_fetch "$github/prometheus/$tool/releases/download/v${!version}/$tool-${!version}.linux-$arch.tar.gz" \
      "${!sha}" "$dir/$tool.tar.gz" || return 1
    tar -C "$dir" --no-same-owner -xzf "$dir/$tool.tar.gz" || return 1
  done
  install -m 755 "$dir"/prometheus-*/{prometheus,promtool} "$dir"/alertmanager-*/{alertmanager,amtool} \
    "$dir"/node_exporter-*/node_exporter /usr/local/bin/ || return 1
  for entry in loki:LOKI:loki:LOKI logcli:LOGCLI:loki:LOKI alloy:ALLOY:alloy:ALLOY; do
    IFS=: read -r tool name repo version <<<"$entry"
    version="DEVLAB_${version}_VERSION" sha="DEVLAB_${name}_SHA256_$arch"
    devlab_mon_fetch "$github/grafana/$repo/releases/download/v${!version}/$tool-linux-$arch.zip" \
      "${!sha}" "$dir/$tool.zip" || return 1
    unzip -q -o -d "$dir" "$dir/$tool.zip" || return 1
    install -m 755 "$dir/$tool-linux-$arch" "/usr/local/bin/$tool" || return 1
  done
  version=$DEVLAB_GRAFANA_VERSION sha="DEVLAB_GRAFANA_SHA256_$arch"
  devlab_mon_fetch "$github/grafana/grafana/releases/download/v$version/grafana_${version}_${DEVLAB_GRAFANA_BUILD}_linux_$arch.deb" \
    "${!sha}" "$dir/grafana.deb" || return 1
  # apt reads the file as its own user.
  chmod 755 "$dir" || return 1
  echo "Installing Grafana..."
  devlab_apt_install "$dir/grafana.deb"
}

# devlab_mon_user <name> [group...]: a system user without a login for a service.
devlab_mon_user() {
  local name=$1 group
  shift
  id "$name" &>/dev/null ||
    useradd --system --no-create-home --home-dir "/var/lib/$name" --shell /usr/sbin/nologin "$name" || return 1
  for group in "$@"; do usermod -aG "$group" "$name" || return 1; done
}

# devlab_mon_unit <name> <description> <command> [extra line of the service section]
devlab_mon_unit() {
  cat >"/etc/systemd/system/$1.service" <<UNIT
[Unit]
Description=$2
After=network.target

[Service]
User=$1
StateDirectory=$1
WorkingDirectory=/var/lib/$1
ExecStart=$3
Restart=always
RestartSec=2
${4:-}

[Install]
WantedBy=multi-user.target
UNIT
}

# devlab_mon_services: users, units, the pager and the customers; nothing is started.
devlab_mon_services() {
  # shellcheck disable=SC2016 # systemd replaces $MAINPID
  local name reload='ExecReload=/bin/kill -HUP $MAINPID'
  for name in prometheus alertmanager loki customers; do devlab_mon_user "$name" || return 1; done
  devlab_mon_user alloy adm systemd-journal || return 1
  # Prometheus lets every website read its API unless told otherwise: '^$' matches no website.
  devlab_mon_unit prometheus "Prometheus, collects metrics" \
    "/usr/local/bin/prometheus --config.file=/etc/prometheus/prometheus.yml --storage.tsdb.path=/var/lib/prometheus --storage.tsdb.retention.time=2d --web.listen-address=127.0.0.1:19090 --web.external-url=http://mon:9090 --web.cors.origin=^\$\$" \
    "$reload" || return 1
  devlab_mon_unit alertmanager "Alertmanager, sends alerts to people" \
    "/usr/local/bin/alertmanager --config.file=/etc/alertmanager/alertmanager.yml --storage.path=/var/lib/alertmanager --web.listen-address=127.0.0.1:19093 --cluster.listen-address= --web.external-url=http://mon:9093" \
    "$reload" || return 1
  devlab_mon_unit loki "Loki, stores logs" "/usr/local/bin/loki -config.file=/etc/loki/config.yaml" || return 1
  devlab_mon_unit alloy "Grafana Alloy, ships logs" \
    "/usr/local/bin/alloy run --disable-reporting --server.http.listen-addr=127.0.0.1:12345 --storage.path=/var/lib/alloy /etc/alloy/config.alloy" \
    "$reload" || return 1
  devlab_mon_pager_service || return 1
  devlab_mon_unit customers "Customers who visit the shop all the time" \
    "/usr/bin/python3 /usr/local/lib/devlab/customers.py" "EnvironmentFile=-/etc/default/customers" || return 1
  devlab_mon_customers >/usr/local/lib/devlab/customers.py || return 1
  systemctl daemon-reload
}

# devlab_mon_pager_service: the pager as a service with a user of its own; not started. It listens on
# 127.0.0.1:9095, or on the address in the service's environment variable PAGER_ADDRESS (capstone.sh).
devlab_mon_pager_service() {
  devlab_mon_user pager || return 1
  install -d -m 755 /usr/local/lib/devlab || return 1
  devlab_mon_pager >/usr/local/lib/devlab/pager.py || return 1
  devlab_mon_unit pager "The pager: writes down every alert message it gets" \
    "/usr/bin/python3 /usr/local/lib/devlab/pager.py"
}

# The pager (7.6, 7.7): Alertmanager's webhook. One JSON line per message in /var/lib/pager/messages.
devlab_mon_pager() {
  cat <<'PY'
"""The pager of Acme Tea Co.: takes messages from Alertmanager and writes each one down as a line."""
import json
import os
import time
from http.server import BaseHTTPRequestHandler, HTTPServer

FILE = "/var/lib/pager/messages"


class Pager(BaseHTTPRequestHandler):
    timeout = 10

    def do_POST(self):
        size = min(int(self.headers.get("Content-Length") or 0), 1_000_000)
        try:
            message = json.loads(self.rfile.read(size))
            alerts = [
                {"name": a["labels"].get("alertname", ""), "status": a["status"], "labels": a["labels"],
                 "annotations": a.get("annotations", {}), "startsAt": a.get("startsAt", "")}
                for a in message["alerts"]
            ]
        except (ValueError, KeyError, TypeError):
            self.send_error(400, "not a message from Alertmanager")
            return
        line = {"time": time.strftime("%H:%M:%S"), "at": time.time(), "path": self.path,
                "status": message.get("status"), "alerts": alerts}
        with open(FILE, "a", encoding="utf-8") as f:
            f.write(json.dumps(line) + "\n")
        names = ", ".join(sorted({a["name"] for a in alerts}))
        print(f"{line['status']}: {names}", flush=True)
        self.send_response(204)
        self.end_headers()

    def log_message(self, *args):
        pass


open(FILE, "a", encoding="utf-8").close()  # So that there is a file to read before the first message.
HTTPServer((os.environ.get("PAGER_ADDRESS") or "127.0.0.1", 9095), Pager).serve_forever()
PY
}

# The customers (D55): five requests a second through nginx, every tenth one an order, also while the
# shop is slow: new customers don't wait for the ones before them. /etc/default/customers can name
# two products that don't exist: BROKEN_ORDER, which one customer tries to order again and again, and
# BROKEN_LINK, which some look at (7.2). They never list all orders: that list only grows, and would
# get slower by itself.
devlab_mon_customers() {
  cat <<'PY'
"""Customers of Acme Tea Co.: they look at products and order, all the time, at the same pace."""
import http.client
import itertools
import json
import os
import random
import threading
import time

PAUSE = 0.2
PATIENCE = 10  # seconds until a customer gives up
HEADERS = {"Content-Type": "application/json", "User-Agent": "customer"}
broken_order = os.environ.get("BROKEN_ORDER")
broken_link = os.environ.get("BROKEN_LINK")
room = threading.BoundedSemaphore(int(PATIENCE / PAUSE))


def ask(method, path, body):
    shop = http.client.HTTPConnection("127.0.0.1", 80, timeout=PATIENCE)
    try:
        shop.request(method, path, json.dumps(body) if body else None, HEADERS)
        shop.getresponse().read()
    except (OSError, http.client.HTTPException):
        pass  # The shop is down or slow. Customers come back.
    finally:
        shop.close()
        room.release()


def visit(n):
    if n % 10 == 0:
        return "POST", "/api/orders", {"productId": random.randint(1, 4), "quantity": random.randint(1, 3)}
    if broken_order and n % 25 == 7:
        return "POST", "/api/orders", {"productId": int(broken_order), "quantity": 1}
    if broken_link and n % 35 == 13:
        return "GET", f"/api/products/{broken_link}", None
    if n % 3 == 0:
        return "GET", "/api/products", None
    return "GET", f"/api/products/{random.randint(1, 4)}", None


start = time.monotonic()
for n in itertools.count():
    if room.acquire(blocking=False):  # Nobody comes into a shop that is full.
        threading.Thread(target=ask, args=visit(n), daemon=True).start()
    time.sleep(max(0.0, start + (n + 1) * PAUSE - time.monotonic()))
PY
}

# ---------------------------------------------------------------------------------------------
# The shop

# The jar of this module logs requests (D54). Older labs keep the one that shop.sh pins.
DEVLAB_MON_SHOP_VERSION=apps-v0.6.0
DEVLAB_MON_SHOP_SHA256=cbdd67cf662036df179430d993592d8ea336dfb928530e61bf20fb610e8d02ac

# devlab_mon_shop: shop's program and user, and an empty database with a new password.
devlab_mon_shop() {
  local password
  # shellcheck disable=SC2034 # shop.sh reads them
  {
    DEVLAB_SHOP_VERSION=$DEVLAB_MON_SHOP_VERSION
    DEVLAB_SHOP_URL="https://github.com/Abdurokhman-Kahramonov/devlab/releases/download/$DEVLAB_MON_SHOP_VERSION/shop.jar"
    DEVLAB_SHOP_SHA256=$DEVLAB_MON_SHOP_SHA256
  }
  devlab_install_shop || return 1
  if ! command -v java >/dev/null || ! id shop &>/dev/null; then
    echo "devlab: Java or the user shop is missing" >&2
    return 1
  fi
  devlab_pg_install || return 1
  # Ends open transactions, and starts a cluster that was stopped alone.
  systemctl restart postgresql && devlab_pg_wait 60 || return 1
  password=$(openssl rand -hex 16) && [ -n "$password" ] || return 1
  if [ "$(devlab_pg_sql "select 1 from pg_roles where rolname = 'shop'")" != 1 ]; then
    devlab_pg_sql "create role shop" || return 1
  fi
  # Through stdin: sudo and runuser write their command line into the journal, which 7.3 ships to Loki.
  (cd / && runuser -u postgres -- psql -X -q -v ON_ERROR_STOP=1) \
    <<<"alter role shop login password '$password'" || return 1
  devlab_pg_sql "drop database if exists shop with (force)" || return 1
  devlab_pg_sql "create database shop owner shop" || return 1
  rm -rf /etc/shop
  install -d -o root -g shop -m 750 /etc/shop || return 1
  (umask 027 && cat >/etc/shop/shop.env) <<ENV || return 1
SERVER_ADDRESS=127.0.0.1
DB_URL=jdbc:postgresql://localhost:5432/shop
DB_USER=shop
DB_PASSWORD=$password
CHAOS_ENABLED=true
LOG_FORMAT=plain
ENV
  chown root:shop /etc/shop/shop.env
}

# devlab_mon_shop_config: shop (on 127.0.0.1:8080) and nginx (on port 80) as every lab finds them.
devlab_mon_shop_config() {
  local problem
  cat >/etc/systemd/system/shop.service <<'UNIT' || return 1
[Unit]
Description=shop
After=network.target postgresql.service

[Service]
User=shop
EnvironmentFile=/etc/shop/shop.env
ExecStart=/usr/bin/java -Xmx256m -jar /opt/shop/shop.jar
SuccessExitStatus=143
Restart=always
RestartSec=2

[Install]
WantedBy=multi-user.target
UNIT
  find /etc/nginx/sites-enabled /etc/nginx/conf.d -mindepth 1 -delete || return 1
  cat >/etc/nginx/sites-available/shop <<'NGINX' || return 1
# The access log as JSON, with the id that shop gets in X-Request-Id and logs too. The path as it was
# sent ($request_uri): decoded, it could hold bytes that are no text.
log_format shop_json escape=json
  '{"time":"$time_iso8601","client":"$remote_addr","method":"$request_method","path":"$request_uri",'
  '"status":$status,"seconds":$request_time,"requestId":"$request_id","agent":"$http_user_agent"}';

server {
    listen 80 default_server;
    listen [::]:80 default_server;
    access_log /var/log/nginx/shop.log shop_json;

    # The switches for faults and the metrics are for the VM itself, not for customers.
    location /chaos { return 404; }
    location /actuator { return 404; }

    location / {
        proxy_pass http://127.0.0.1:8080;
        proxy_set_header Host $host;
        proxy_set_header X-Real-IP $remote_addr;
        proxy_set_header X-Request-Id $request_id;
    }
}
NGINX
  ln -sf ../sites-available/shop /etc/nginx/sites-enabled/shop || return 1
  if ! problem=$(nginx -t 2>&1); then
    echo "$problem" >&2
    return 1
  fi
}

# devlab_mon_shop_start: starts shop, which fills its empty database with the first products.
devlab_mon_shop_start() {
  systemctl daemon-reload || return 1
  systemctl enable --quiet shop nginx || return 1
  systemctl reset-failed shop nginx 2>/dev/null || true
  systemctl restart shop || return 1
  if ! devlab_wait_shop 120 || ! devlab_port_8080_is_service; then
    echo "devlab: shop.service doesn't answer on port 8080:" >&2
    journalctl -u shop -n 20 --no-pager >&2
    return 1
  fi
  # Enough for all customers.
  devlab_pg_sql -d shop "update products set stock = 100000000" || return 1
  systemctl restart nginx
}

# ---------------------------------------------------------------------------------------------
# The tools' smallest configuration that starts

devlab_mon_config() {
  rm -rf /etc/prometheus /etc/alertmanager /etc/loki /etc/alloy
  install -d -m 755 /etc/prometheus/rules /etc/alertmanager /etc/loki /etc/alloy || return 1
  cat >/etc/prometheus/prometheus.yml <<'YAML' || return 1
# Prometheus reads this file at its start and after `sudo systemctl reload prometheus`.
global:
  scrape_interval: 5s
  evaluation_interval: 5s

scrape_configs:
  - job_name: prometheus
    static_configs:
      - targets: ["127.0.0.1:19090"]
YAML
  cat >/etc/alertmanager/alertmanager.yml <<'YAML' || return 1
# Alertmanager reads this file at its start and after `sudo systemctl reload alertmanager`.
route:
  receiver: nobody

receivers:
  - name: nobody
YAML
  cat >/etc/loki/config.yaml <<'YAML' || return 1
# One small Loki for one server: everything in one process, data in /var/lib/loki.
auth_enabled: false
analytics:
  reporting_enabled: false
server:
  http_listen_address: 127.0.0.1
  http_listen_port: 3100
  grpc_listen_address: 127.0.0.1
  grpc_listen_port: 9096
  log_level: warn
common:
  instance_addr: 127.0.0.1
  path_prefix: /var/lib/loki
  replication_factor: 1
  ring:
    kvstore:
      store: inmemory
  storage:
    filesystem:
      chunks_directory: /var/lib/loki/chunks
      rules_directory: /var/lib/loki/rules
schema_config:
  configs:
    - from: "2026-01-01"
      store: tsdb
      object_store: filesystem
      schema: v13
      index:
        prefix: index_
        period: 24h
YAML
  cat >/etc/alloy/config.alloy <<'ALLOY' || return 1
// Alloy reads this file at its start and after `sudo systemctl reload alloy`.
logging {
  level = "warn"
}
ALLOY
  devlab_mon_grafana_config
}

# Grafana: only local users, no reports home, no plugins from the internet, its own alerts off
# (Alertmanager does that here).
devlab_mon_grafana_config() {
  # The last two: folders of the learner's (7.5) and of its tutorial.
  rm -rf /etc/grafana/provisioning /etc/grafana/grafana.ini /etc/grafana/dashboards /etc/grafana/practice
  install -d -o root -g grafana -m 755 /etc/grafana/provisioning/{datasources,dashboards,plugins,alerting} || return 1
  (umask 027 && cat >/etc/grafana/grafana.ini) <<INI || return 1
[paths]
# The package looks for the plugins it brings (Prometheus, Loki) in the data folder, which a reset empties.
bundled_plugins = /usr/share/grafana/data/plugins-bundled
[server]
http_addr = 127.0.0.1
http_port = 13000
domain = mon
root_url = http://mon:3000/
[security]
admin_user = learner
admin_password = $DEVLAB_GRAFANA_LEARNER_PASSWORD
disable_gravatar = true
[users]
allow_sign_up = false
[analytics]
reporting_enabled = false
check_for_updates = false
check_for_plugin_updates = false
feedback_links_enabled = false
[news]
news_feed_enabled = false
[snapshots]
enabled = false
external_enabled = false
[plugins]
preinstall_disabled = true
plugin_admin_enabled = false
[unified_alerting]
enabled = false
[log]
level = warn
INI
  chown root:grafana /etc/grafana/grafana.ini
}

# ---------------------------------------------------------------------------------------------
# Provision, reset, start

# devlab_mon_provision: everything, once, from cloud-init. Only PostgreSQL keeps running in `clean`.
devlab_mon_provision() {
  grep -qE '[[:space:]]mon$' /etc/hosts || echo '127.0.0.1 mon' >>/etc/hosts
  devlab_apt_install nginx python3 unzip openssl || return 1
  devlab_mon_tools || return 1
  # Once from start to end: shows that all of it starts and that the guard works.
  devlab_mon_reset || return 1
  devlab_mon_start loki alloy prometheus alertmanager pager grafana-server customers || return 1
  devlab_mon_stop
  systemctl disable --now shop nginx >/dev/null 2>&1
}

# devlab_mon_stop: every tool and the customers, also the learner's node_exporter.
devlab_mon_stop() {
  local name
  for name in "${DEVLAB_MON_SERVICES[@]}"; do
    systemctl disable --now "$name" >/dev/null 2>&1 || true
    systemctl reset-failed "$name" >/dev/null 2>&1 || true
  done
  # The Alloy of 7.3's tutorial. Its folder remembers what it has sent to a Loki that is now empty.
  systemctl stop tea-alloy >/dev/null 2>&1 || true
  systemctl reset-failed tea-alloy >/dev/null 2>&1 || true
  rm -rf /tmp/tea-alloy
}

# devlab_mon_empty_journal: yesterday's lines would count in today's answers, and Alloy would ship them.
devlab_mon_empty_journal() {
  journalctl --quiet --rotate --vacuum-size=1K ||
    echo "devlab: the journal could not be emptied; old lines may show up in this lab" >&2
}

# devlab_mon_reset: for setup scripts: the tools stopped, empty and with the smallest configuration,
# a shop that has just opened, an empty journal, the learner's folders empty. Puts back what the
# learner may have changed, so setup works on a used VM too.
devlab_mon_reset() {
  local name
  devlab_mon_stop
  # What 7.7 adds: a report that locks a table, a backup, and the network of a server that is gone.
  # One by one: a unit the learner deleted would make one call fail for all of them.
  for name in nightly-report.timer nightly-report.service backup.service devlab-shop2net.service; do
    systemctl disable --now "$name" >/dev/null 2>&1 || systemctl stop "$name" >/dev/null 2>&1 || true
  done
  ip link delete shop2net >/dev/null 2>&1 || true
  rm -rf /etc/systemd/system/{nightly-report.timer,nightly-report.service,backup.service,devlab-shop2net.service}{,.d}
  rm -f /etc/postgresql/*/main/conf.d/devlab-*.conf
  systemctl stop shop nginx >/dev/null 2>&1 || true
  for name in "${DEVLAB_MON_SERVICES[@]}" shop nginx postgresql; do
    # Also a masked unit, and a full copy of a package's unit.
    rm -rf "/etc/systemd/system/${name:?}.service.d" "/etc/systemd/system/${name:?}.service"
  done
  for name in prometheus alertmanager loki alloy pager customers node_exporter; do
    rm -rf "/var/lib/${name:?}"
  done
  # The learner makes this user in 7.4.
  if id node_exporter &>/dev/null; then
    pkill -KILL -u node_exporter || true
    userdel node_exporter || return 1
  fi
  install -d -o grafana -g grafana -m 755 /var/lib/grafana || return 1
  find /var/lib/grafana -mindepth 1 -delete || return 1
  rm -f /etc/default/customers
  devlab_mon_empty_journal
  devlab_mon_services || return 1
  devlab_mon_config || return 1
  devlab_guard prometheus 9090 19090 || return 1
  devlab_guard alertmanager 9093 19093 || return 1
  devlab_guard grafana-server 3000 13000 || return 1
  devlab_mon_shop || return 1
  devlab_mon_shop_config || return 1
  devlab_mon_shop_start || return 1
  : >/var/log/nginx/shop.log
  : >/var/log/nginx/error.log
  truncate -c -s 0 /var/log/postgresql/*.log
  rm -f /usr/local/bin/{backup,nightly-report}
  rm -rf /var/lib/devlab/7.7-api-is-slow
  rm -rf /home/learner/answers /home/learner/practice
  install -d -o learner -g learner -m 755 /home/learner/answers
}

# devlab_mon_start <service...>: starts them, also at boot, and waits until each one answers.
devlab_mon_start() {
  local name
  for name in "$@"; do
    if ! systemctl enable --now "$name" >/dev/null 2>&1; then
      journalctl -u "$name" -n 20 --no-pager >&2
      return 1
    fi
  done
  for name in "$@"; do
    case "$name" in
    prometheus) devlab_mon_wait "$name" "$DEVLAB_PROMETHEUS_URL/-/ready" && devlab_guard_test "$DEVLAB_PROMETHEUS_URL/-/ready" ;;
    alertmanager) devlab_mon_wait "$name" "$DEVLAB_ALERTMANAGER_URL/-/ready" && devlab_guard_test "$DEVLAB_ALERTMANAGER_URL/-/ready" ;;
    grafana-server) devlab_mon_wait "$name" "$DEVLAB_GRAFANA_URL/api/health" && devlab_guard_test "$DEVLAB_GRAFANA_URL/api/health" ;;
    loki) devlab_mon_wait "$name" "$DEVLAB_LOKI_URL/ready" ;;
    alloy) devlab_mon_wait "$name" http://127.0.0.1:12345/-/ready ;;
    # It only takes messages: a GET is "not implemented".
    pager) devlab_mon_wait "$name" http://127.0.0.1:9095/ 501 ;;
    *) sleep 1 && systemctl is-active --quiet "$name" ;;
    esac || {
      echo "devlab: $name doesn't run" >&2
      return 1
    }
  done
}

# devlab_mon_wait <service> <url> [status]: until it answers with 200 (or <status>), at most two minutes.
devlab_mon_wait() {
  local deadline=$((SECONDS + 120))
  until [ "$(curl -s -m 5 -o /dev/null -w '%{http_code}' "$2")" = "${3:-200}" ]; do
    if [ "$SECONDS" -ge "$deadline" ]; then
      echo "devlab: $1 doesn't answer:" >&2
      journalctl -u "$1" -u "devlab-guard@$1" -n 20 --no-pager >&2
      return 1
    fi
    sleep 1
  done
}

# ---------------------------------------------------------------------------------------------
# What an earlier lab ends with, for the labs that build on it

# devlab_mon_with_json (7.2): shop logs JSON, with a line for every request.
devlab_mon_with_json() {
  sed -i '/^LOG_/d' /etc/shop/shop.env || return 1
  printf 'LOG_FORMAT=ecs\nLOG_REQUESTS=true\n' >>/etc/shop/shop.env || return 1
  # Without the plain lines of the first start: LogQL can't count over lines that are no JSON.
  systemctl stop shop || return 1
  devlab_mon_empty_journal
  systemctl start shop || return 1
  devlab_wait_shop 120
}

# devlab_mon_with_metrics (7.4): Prometheus also watches shop and, through node_exporter, the server.
devlab_mon_with_metrics() {
  devlab_mon_user node_exporter || return 1
  devlab_mon_unit node_exporter "node_exporter: numbers of this server for Prometheus" \
    "/usr/local/bin/node_exporter --web.listen-address=127.0.0.1:9100" || return 1
  cat >>/etc/prometheus/prometheus.yml <<'YAML' || return 1

  - job_name: node
    static_configs:
      - targets: ["127.0.0.1:9100"]

  - job_name: shop
    metrics_path: /actuator/prometheus
    static_configs:
      - targets: ["127.0.0.1:8080"]
YAML
  systemctl daemon-reload || return 1
  devlab_mon_start node_exporter prometheus
}

# devlab_mon_chaos_off: ends what a check did to shop (errors, slow answers).
devlab_mon_chaos_off() { curl -fsS -m 5 -o /dev/null -X POST http://127.0.0.1:8080/chaos/reset; }

# devlab_mon_chaos <path and query>: a fault in shop, such as errors?percent=30. It ends with
# devlab_mon_chaos_off, or by itself after four minutes: so also when a check is killed.
devlab_mon_chaos() {
  local try
  systemctl stop devlab-chaos-off.timer devlab-chaos-off.service 2>/dev/null
  # A timer that was just stopped may still be loaded for a moment: then systemd-run refuses the name.
  for try in 1 2 3 4 5; do
    systemd-run --quiet --collect --unit=devlab-chaos-off --on-active=240 \
      curl -fsS -m 5 -o /dev/null -X POST http://127.0.0.1:8080/chaos/reset 2>/dev/null && break
    [ "$try" = 5 ] && return 1
    systemctl reset-failed devlab-chaos-off.timer devlab-chaos-off.service 2>/dev/null
    sleep 1
  done
  curl -fsS -m 5 -o /dev/null -X POST "http://127.0.0.1:8080/chaos/$1"
}
