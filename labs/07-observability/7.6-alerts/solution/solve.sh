#!/usr/bin/env bash
# Lab 7.6 solution. As root where the learner would use sudo.
set -euo pipefail
cat >/etc/prometheus/rules/shop.yml <<'YAML'
groups:
  - name: shop
    rules:
      - alert: ShopDown
        expr: up{job="shop"} == 0
        for: 15s
        labels:
          severity: page
        annotations:
          summary: The shop doesn't answer
      - alert: ShopErrors
        expr: >-
          sum(rate(http_server_requests_seconds_count{job="shop",status=~"5.."}[30s]))
          / sum(rate(http_server_requests_seconds_count{job="shop"}[30s])) > 0.1
        for: 15s
        labels:
          severity: page
        annotations:
          summary: "{{ $value | humanizePercentage }} of the shop's answers are errors"
      - alert: DiskAlmostFull
        expr: node_filesystem_avail_bytes{mountpoint="/"} / node_filesystem_size_bytes{mountpoint="/"} < 0.1
        for: 15s
        labels:
          severity: ticket
        annotations:
          summary: Only {{ $value | humanizePercentage }} of the disk is available
YAML
cat >>/etc/prometheus/prometheus.yml <<'YAML'

rule_files:
  - /etc/prometheus/rules/*.yml

alerting:
  alertmanagers:
    - static_configs:
        - targets: ["127.0.0.1:19093"]
YAML
promtool check config /etc/prometheus/prometheus.yml
systemctl reload prometheus

cat >/etc/alertmanager/alertmanager.yml <<'YAML'
route:
  receiver: tickets
  group_by: [severity]
  group_wait: 5s
  group_interval: 10s
  repeat_interval: 4h
  routes:
    - matchers: ['severity="page"']
      receiver: phone

receivers:
  - name: phone
    webhook_configs:
      - url: http://127.0.0.1:9095/page
  - name: tickets
    webhook_configs:
      - url: http://127.0.0.1:9095/ticket
YAML
amtool check-config /etc/alertmanager/alertmanager.yml
systemctl reload alertmanager
