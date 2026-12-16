#!/usr/bin/env bash
# Lab 7.3 solution. As root where the learner would use sudo.
set -euo pipefail
cat >/etc/alloy/config.alloy <<'ALLOY'
// The shop: its journal.
loki.source.journal "shop" {
  matches    = "_SYSTEMD_UNIT=shop.service"
  labels     = { app = "shop" }
  forward_to = [loki.process.shop.receiver]
}

loki.process "shop" {
  stage.json {
    expressions = { level = "log.level" }
  }
  stage.labels {
    values = { level = "" }
  }
  forward_to = [loki.write.local.receiver]
}

// nginx: a file.
local.file_match "nginx" {
  path_targets = [{ __path__ = "/var/log/nginx/shop.log", app = "nginx" }]
}

loki.source.file "nginx" {
  targets    = local.file_match.nginx.targets
  forward_to = [loki.write.local.receiver]
}

loki.write "local" {
  endpoint {
    url = "http://127.0.0.1:3100/loki/api/v1/push"
  }
}
ALLOY
alloy validate /etc/alloy/config.alloy
systemctl reload alloy
sleep 45 # until customers have followed the old link
sudo -iu learner bash -euo pipefail <<'LEARNER'
logcli query --quiet --limit 1 --since 1h -o raw '{app="nginx"} | json | status = 404' | jq -r .path | sed 's#.*/##' >~/answers/missing.txt
echo 'sum by (path) (count_over_time({app="shop"} | json | status >= 400 [5m]))' >~/answers/errors.logql
cat ~/answers/*
logcli instant-query --quiet "$(cat ~/answers/errors.logql)"
LEARNER
