#!/usr/bin/env bash
# Lab 7.4 solution. As root where the learner would use sudo.
set -euo pipefail
id node_exporter &>/dev/null || useradd --system --no-create-home --shell /usr/sbin/nologin node_exporter
cat >/etc/systemd/system/node_exporter.service <<'UNIT'
[Unit]
Description=node_exporter: numbers of this server for Prometheus

[Service]
User=node_exporter
ExecStart=/usr/local/bin/node_exporter --web.listen-address=127.0.0.1:9100
Restart=on-failure

[Install]
WantedBy=multi-user.target
UNIT
systemctl daemon-reload
systemctl enable --now node_exporter

cat >>/etc/prometheus/prometheus.yml <<'YAML'

  - job_name: node
    static_configs:
      - targets: ["127.0.0.1:9100"]

  - job_name: shop
    metrics_path: /actuator/prometheus
    static_configs:
      - targets: ["127.0.0.1:8080"]
YAML
promtool check config /etc/prometheus/prometheus.yml
systemctl reload prometheus

sudo -iu learner bash -euo pipefail <<'LEARNER'
cd ~/answers
echo '100 * node_memory_MemAvailable_bytes / node_memory_MemTotal_bytes' >memory.promql
echo 'sum(rate(http_server_requests_seconds_count[1m]))' >rate.promql
echo 'sum by (status) (rate(http_server_requests_seconds_count[1m]))' >status.promql
LEARNER
sleep 30 # until there are two values to compare
