#!/usr/bin/env bash
# Lab 3.4 check. Commands are single-quoted on purpose (they run later, in check()).
# Reads Compose's own state (D31): container labels, `docker compose config`, docker inspect; then
# proves PostgreSQL and Redis are really used from their side (the shop's health doesn't show it).
# shellcheck disable=SC2016
# shellcheck source=/dev/null
source /opt/devlab/lib/check.sh
# shellcheck source=/dev/null
source /opt/devlab/lib/docker.sh
devlab_check_trap

STACK=/home/learner/stack
PASSWORD=$(cat /var/lib/devlab/3.4-compose-stack/db-password 2>/dev/null || true)
ENV_PASSWORD=$(sed -n 's/^DB_PASSWORD=//p' "$STACK/.env" 2>/dev/null | head -n 1)
VM_IP=$(devlab_vm_address || true)

# The container of a Compose service in project "stack", as docker inspect JSON (or null).
service_json() {
  local id
  id=$(docker ps -aq --filter label=com.docker.compose.project=stack \
    --filter "label=com.docker.compose.service=$1" | head -n 1)
  if [ -n "$id" ]; then docker container inspect "$id" | jq '.[0]'; else echo null; fi
}
PROXY=$(service_json proxy)
SHOP=$(service_json shop)
DB=$(service_json db)
CACHE=$(service_json cache)
DB_ID=$(jq -r '.Id // empty' <<<"$DB")
CACHE_ID=$(jq -r '.Id // empty' <<<"$CACHE")
# The shop container's addresses as an SQL list: '172.18.0.4','...'.
SHOP_IPS=$(jq -r '.NetworkSettings.Networks[]?.IPAddress // empty' <<<"$SHOP" 2>/dev/null |
  grep . | sed "s/.*/'&'/" | paste -sd, -)
CONFIG=$(cd "$STACK" 2>/dev/null && docker compose config --format json 2>/dev/null) || CONFIG=null
[ -n "$CONFIG" ] || CONFIG=null
export STACK PASSWORD ENV_PASSWORD VM_IP PROXY SHOP DB CACHE DB_ID CACHE_ID CONFIG SHOP_IPS

check "the containers belong to the Compose project stack, started in $STACK" '
  for s in "$PROXY" "$SHOP" "$DB" "$CACHE"; do
    jq -e ".Config.Labels[\"com.docker.compose.project.working_dir\"] == \"$STACK\"" <<<"$s" || exit 1
  done'
if [ "$DB" = null ] && docker container inspect db >/dev/null 2>&1; then
  info "There is a container named db, but Compose didn't create it (no compose labels). Remove the containers you started with docker run and use docker compose up -d."
fi
check "the four services proxy, shop, db and cache are running" '
  for s in "$PROXY" "$SHOP" "$DB" "$CACHE"; do jq -e ".State.Running == true" <<<"$s" || exit 1; done'
check "db and shop are healthy (each has a healthcheck that passes)" '
  for s in "$DB" "$SHOP"; do jq -e ".State.Health.Status == \"healthy\"" <<<"$s" || exit 1; done'
check "shop waits for a healthy db (depends_on with condition: service_healthy)" \
  'jq -e ".services.shop.depends_on.db.condition == \"service_healthy\"" <<<"$CONFIG"'
check "every service restarts by itself (restart: unless-stopped, or always)" '
  for s in "$PROXY" "$SHOP" "$DB" "$CACHE"; do
    jq -e ".HostConfig.RestartPolicy.Name | . == \"unless-stopped\" or . == \"always\"" <<<"$s" || exit 1
  done'
check "only proxy publishes a port: 80, on every VM address" '
  jq -e "(.HostConfig.PortBindings[\"80/tcp\"] // []) as \$b | (\$b | length) > 0
    and all(\$b[]; .HostPort == \"80\" and (.HostIp == \"\" or .HostIp == \"0.0.0.0\" or .HostIp == \"::\"))
    and any(\$b[]; .HostIp == \"\" or .HostIp == \"0.0.0.0\")
    and (.HostConfig.PortBindings | keys == [\"80/tcp\"])" <<<"$PROXY" || exit 1
  for s in "$SHOP" "$DB" "$CACHE"; do
    jq -e "(.HostConfig.PortBindings // {}) | length == 0" <<<"$s" || exit 1
  done'
for pair in "db:5432" "cache:6379" "shop:8080"; do
  svc=${pair%%:*}
  var=$(tr '[:lower:]' '[:upper:]' <<<"$svc")
  if jq -e '(.HostConfig.PortBindings // {}) | length > 0' <<<"${!var}" >/dev/null 2>&1; then
    info "$svc publishes a port. Inside the stack, services reach each other by name over Compose's network; a published ${pair#*:} is open to everyone who can reach the VM."
  fi
done
if [ -n "$VM_IP" ]; then
  check "http://$VM_IP/api/products (through proxy) lists the shop's products" \
    'curl -fs -m 10 "http://$VM_IP/api/products" | jq -e "length >= 5"'
else
  check "the shop answers on the VM's address, port 80 (devlab could not find the address)" 'false'
fi
# From PostgreSQL's side: the seeded table is there, and the shop container holds a connection.
check "the shop really uses PostgreSQL (products in db, a session from the shop container)" '
  test -n "$DB_ID" || exit 1
  n=$(docker exec "$DB_ID" psql -U shop -d shop -tAc "SELECT count(*) FROM products" 2>/dev/null) || exit 1
  test "${n:-0}" -ge 5 || exit 1
  test -n "$SHOP_IPS" || exit 1
  s=$(docker exec "$DB_ID" psql -U shop -d shop -tAc "SELECT count(*) FROM pg_stat_activity WHERE host(client_addr) IN ($SHOP_IPS)") || exit 1
  test "${s:-0}" -ge 1'
# Only single products are cached (products::<id>, 60 s), not the list; ask for two of them.
check "the shop really uses Redis (cached products in cache)" '
  test -n "$CACHE_ID" && test -n "$VM_IP" || exit 1
  for id in 1 2 1 2; do curl -fs -m 10 -o /dev/null "http://$VM_IP/api/products/$id" || exit 1; done
  test -n "$(docker exec "$CACHE_ID" redis-cli --scan --pattern "products::*" 2>/dev/null)"'
check "db keeps its data in the named volume dbdata at /var/lib/postgresql/data" '
  jq -e "any(.Mounts[]?; .Type == \"volume\" and .Name == \"stack_dbdata\" and .Destination == \"/var/lib/postgresql/data\")" <<<"$DB"'
check "the database password is not written in compose.yaml (it comes from .env)" '
  f=$(ls "$STACK"/compose.yaml "$STACK"/compose.yml "$STACK"/docker-compose.yaml "$STACK"/docker-compose.yml 2>/dev/null | head -n 1)
  test -n "$f" || exit 1
  for p in "$PASSWORD" "$ENV_PASSWORD"; do
    if [ -n "$p" ] && grep -qF "$p" "$f"; then exit 1; fi
  done'
finish
