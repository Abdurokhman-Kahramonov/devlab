#!/usr/bin/env bash
# Lab 7.5 solution. As root where the learner would use sudo.
set -euo pipefail
cat >/etc/grafana/provisioning/datasources/prometheus.yml <<'YAML'
apiVersion: 1
datasources:
  - name: Prometheus
    uid: prometheus
    type: prometheus
    url: http://127.0.0.1:19090
    isDefault: true
YAML
cat >/etc/grafana/provisioning/dashboards/acme.yml <<'YAML'
apiVersion: 1
providers:
  - name: acme
    type: file
    options:
      path: /etc/grafana/dashboards
YAML
mkdir -p /etc/grafana/dashboards
cat >/etc/grafana/dashboards/shop.json <<'JSON'
{
  "uid": "shop",
  "title": "Shop",
  "schemaVersion": 41,
  "refresh": "5s",
  "time": {"from": "now-15m", "to": "now"},
  "panels": [
    {
      "id": 1, "title": "Requests", "type": "timeseries",
      "gridPos": {"x": 0, "y": 0, "w": 12, "h": 8},
      "datasource": {"type": "prometheus", "uid": "prometheus"},
      "fieldConfig": {"defaults": {"unit": "reqps"}, "overrides": []},
      "targets": [{"refId": "A", "expr": "sum(rate(http_server_requests_seconds_count[1m]))"}]
    },
    {
      "id": 2, "title": "Errors", "type": "timeseries",
      "gridPos": {"x": 12, "y": 0, "w": 12, "h": 8},
      "datasource": {"type": "prometheus", "uid": "prometheus"},
      "fieldConfig": {"defaults": {"unit": "percent"}, "overrides": []},
      "targets": [{"refId": "A", "expr": "100 * (sum(rate(http_server_requests_seconds_count{status=~\"5..\"}[1m])) or vector(0)) / sum(rate(http_server_requests_seconds_count[1m]))"}]
    },
    {
      "id": 3, "title": "p95", "type": "timeseries",
      "gridPos": {"x": 0, "y": 8, "w": 12, "h": 8},
      "datasource": {"type": "prometheus", "uid": "prometheus"},
      "fieldConfig": {"defaults": {"unit": "s"}, "overrides": []},
      "targets": [{"refId": "A", "expr": "histogram_quantile(0.95, sum by (le) (rate(http_server_requests_seconds_bucket[1m])))"}]
    },
    {
      "id": 4, "title": "Memory", "type": "timeseries",
      "gridPos": {"x": 12, "y": 8, "w": 12, "h": 8},
      "datasource": {"type": "prometheus", "uid": "prometheus"},
      "fieldConfig": {"defaults": {"unit": "bytes"}, "overrides": []},
      "targets": [{"refId": "A", "expr": "sum(jvm_memory_used_bytes{area=\"heap\"})"}]
    }
  ]
}
JSON
systemctl restart grafana-server
for _ in $(seq 60); do
  if curl -fs -o /dev/null http://mon:3000/api/health; then break; fi
  sleep 1
done
