#!/usr/bin/env bash
# Lab 7.2 solution. As root where the learner would use sudo.
set -euo pipefail
# shellcheck source=/dev/null
source /opt/devlab/lib/shop.sh
sed -i 's/^LOG_FORMAT=.*/LOG_FORMAT=ecs/' /etc/shop/shop.env
echo 'LOG_REQUESTS=true' >>/etc/shop/shop.env
systemctl restart shop
devlab_wait_shop 120
first=$(date -u +%s)
sleep $((130 - first % 60)) # one full minute, and a bit of the next

sudo -iu learner bash -euo pipefail <<'LEARNER'
log() { journalctl -u shop -o cat --no-pager | grep '^{'; }
id=$(log | jq -r 'select(.status == 400 and .path == "/api/orders") | .requestId' | tail -n 1)
product=$(log | jq -r --arg id "$id" 'select(.requestId == $id) | .message' | sed -n 's/.*No product with id //p')
printf 'id=%s\nproduct=%s\n' "$id" "$product" >~/answers/order.txt
minute=$(date -u -d '1 minute ago' +%Y-%m-%dT%H:%M)
{
  echo "minute=$minute"
  log | jq -r --arg m "$minute" 'select(.status >= 400 and (.["@timestamp"] | startswith($m))) | .path' | sort | uniq -c
} >~/answers/errors.txt
cat ~/answers/*.txt
LEARNER
