#!/usr/bin/env bash
# Lab 2.7 solution, web1 part: the shop gave up while there was no database; start it again and
# wait until it answers (Flyway creates its tables on the first start).
set -euo pipefail
# shellcheck source=/dev/null
source /opt/devlab/lib/shop.sh

PGPASSWORD=kettle-orbit-73 psql -X -h db -U shop -d shop -c 'select 1'
systemctl reset-failed shop || true
systemctl restart shop
devlab_wait_shop 180
curl -fsS http://localhost:8080/actuator/health/readiness
