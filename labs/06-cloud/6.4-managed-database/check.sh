#!/usr/bin/env bash
# Lab 6.4 check. What can be tried is tried (D90): the check puts a product of its own into the learner's database, orders it at
# `shop-1`, and asks a server for the order that it has started from the template; it restores the learner's snapshot into a database
# of its own and reads the vouchers there; and it tries to delete the learner's database. Only the security group is read, "as
# written": the emulator filters no database (D86). What nobody answers is unknown, and nothing unknown passes.
#
# Deleting is tried only
#   - when the learner's database says itself that it is protected, asked right before,
#   - when the emulator has just refused it for the check's own database with the same setting (the control of D86),
#   - and with a snapshot of this moment, the net. If the database goes all the same, it comes back from the net, with its port and
#     its groups, also when the check is killed in between: the next one does it first (database_back).
#
# The check's product is called devlab-check-<number>. It and its orders are deleted at the end, or by the next check. Friday's
# orders are compared one by one with what ~/friday.sh has noted, so the check's own order can't disturb them.
#
# ~/shop/db.env is read as `learner`, as data, and only its password (files/shop-db.sh). The password goes to psql through the
# environment, and to `aws` never. No line shows it, or an error text of `aws`, `psql` or the shop.
#
# What waits in the background, or in $(...), gives the check's lock (9) back: a check that is killed must not hold it.
# shellcheck disable=SC2016,SC2153 # a $ in single quotes belongs to jq; the names DB_... and SNAPSHOT come from shop-db.sh
# shellcheck source=/dev/null
source /opt/devlab/lib/check.sh
# shellcheck source=/dev/null
source /opt/devlab/lib/cloud.sh
cd / || exit 1

STATE=/var/lib/devlab/6.4-managed-database
SETTINGS_URL=$DEVLAB_CLOUD_URL/acme-shop-settings/shop.env
DIR=""
UNTESTED=""

# --- Lines ---

# line <message> <reason, or "" when all is well>: PASS, or FAIL and why.
line() {
  if [ -z "$2" ]; then check "$1" true; else check "$1" false; info "$2"; fi
}
# A line that is left out. The end of the check doesn't let the lab pass with one.
later() { UNTESTED=yes; info "Not tested yet: $1"; }
end() {
  if [ -n "$UNTESTED" ] && [ "$DEVLAB_FAILED" = 0 ]; then
    check "everything could be tested" false
    info "Something above wasn't tested. Check again in a moment. If it stays like this, click Reset."
  fi
  finish
}
BROKEN="The test itself didn't work: the emulator doesn't answer as it should. Check again in a moment. If it stays like this, click Reset."
LOCKED="Another psql is still open, in the middle of a transaction, and holds the table. Close it, and check again."

M_LOGIN="the database acme-shop runs, and the password from ~/shop/db.env opens it"
M_SURVIVES="an order at shop-1 is still there on a new server from the template"
M_SNAPSHOT="the snapshot before-friday can be restored, and all vouchers are in it"
M_VOUCHERS="the table vouchers is back in acme-shop, with all its rows and its primary key"
M_ORDERS="the three orders of Friday are still in acme-shop"
M_DELETE="acme-shop can't be deleted: the cloud refuses it"
M_GROUP="only the shop's servers may go to acme-shop (as written)"
M_SECRET="nobody finds the password: not in the user data of the template, and not in S3 without a key"

# --- Asking ---

# go <command...>: in the background; `wait` afterwards.
go() { "$@" 9>&- & }
# ask <file> <aws arguments...>: an answer of AWS, for `go`. Its errors are in <file>-error, and <file>-rc is 0 when it came. No
# answer that is asked for here can be empty, so an empty one is none.
ask() {
  local file=$DIR/$1
  shift
  devlab_cloud_root "$@" --output json >"$file" 2>"$file-error" && [ -s "$file" ]
  echo $? >"$file-rc"
}
# came <file>: AWS has answered.
came() { [ "$(cat "$DIR/$1-rc" 2>/dev/null)" = 0 ]; }
# of <file> <jq arguments...>: a value from one of these answers.
of() { jq -r "${@:2}" "$DIR/$1" 2>/dev/null; }
# plain: only what a name, an address or an id has, on one line.
plain() { tr -cd 'A-Za-z0-9:/_+=,.@%* ()-' | cut -c 1-"${1:-300}"; }

# databases <file>: the list of all databases, new. 1 when it doesn't come: that isn't an empty one.
databases() { ask "$1" rds describe-db-instances; came "$1"; }
# db_is <status> <name>: does the database have this status now? No, too, when nobody answers.
db_is() {
  local file=is-$2 status
  databases "$file" || return 1
  read -r status _ < <(db_where "$2" <"$DIR/$file")
  [ "${status:-}" = "$1" ]
}

# shop <file> <address> <path> [curl arguments...]: a request to the shop on a server; prints the status, the answer is in the
# file. The server is the learner's, so nothing of its answer is shown, and it has a limit.
shop() {
  local file=$DIR/$1 url=http://$2:8080$3
  shift 3
  rm -f "$file"
  (
    exec 9>&-
    ulimit -f 2048
    curl -q -g -s -m 10 --proto '=http' --noproxy '*' -o "$file" -w '%{http_code}' "$@" "$url"
  ) 2>/dev/null || true
}
shop_ready() { [ "$(shop "ready-$1" "$2" /actuator/health/readiness)" = 200 ]; }

# vouchers_at <file> <address> <port> <password>: the vouchers in a database, in one word: good, changed, short (rows are missing),
# none (no such table), nokey, locked, or unknown.
vouchers_at() {
  local file=$DIR/$1 facts there key rc
  shift
  facts=$(db_sql "$@" "$DB_FACTS" 2>/dev/null) || { echo unknown; return; }
  IFS='|' read -r _ _ there key _ <<<"$facts"
  case "$there" in t) ;; f) echo none; return ;; *) echo unknown; return ;; esac
  db_sql "$@" "$DB_VOUCHERS" >"$file" 2>"$file-error"
  rc=$?
  if [ "$rc" = 1 ] || [ "$rc" = 3 ]; then
    # The database has answered, and refused: the table has other columns, or somebody holds it.
    if grep -q 'timeout' "$file-error"; then echo locked; else echo changed; fi
  elif [ "$rc" != 0 ]; then
    echo unknown
  elif ! same_vouchers "$file"; then
    if [ "$(wc -l <"$file")" -lt "$(wc -l <"$STATE/vouchers")" ]; then echo short; else echo changed; fi
  elif [ "$key" != code ]; then
    echo nokey
  else
    echo good
  fi
}

# refuses <name>: tries to delete the database. 0 it is refused, for its protection, and the database still runs; 1 it was
# allowed; 2 nobody knows.
refuses() {
  local error=$DIR/delete-$1
  if devlab_cloud_root rds delete-db-instance --db-instance-identifier "$1" --skip-final-snapshot >/dev/null 2>"$error"; then
    return 1
  fi
  if [ "$(devlab_cloud_error "$error")" != InvalidParameterCombination ] || ! grep -qi 'protect' "$error" || ! db_is available "$1"; then
    return 2
  fi
}

# --- Cleaning up ---

# The check's products in the learner's database, with their orders. `marker` says that there may be one.
marker_back() {
  local status address port password error=$DIR/marker-error rc
  [ -f "$STATE/marker" ] || return 0
  databases marker-databases || return 1
  read -r status address port < <(db_where "$DB" <"$DIR/marker-databases")
  # A database that is gone has taken them along. One that doesn't run has to wait for a later check.
  [ -n "${status:-}" ] || { rm -f "$STATE/marker"; return 0; }
  [ "$status" = available ] || return 0
  password=$(db_password) || return 0
  db_sql "$address" "$port" "$password" "delete from public.orders where product_id in
      (select id from public.products where name ~ '^devlab-check-[0-9a-f]{10}\$');
    delete from public.products where name ~ '^devlab-check-[0-9a-f]{10}\$'" >/dev/null 2>"$error"
  rc=$?
  if [ "$rc" = 0 ] || grep -q 'relation .* does not exist' "$error"; then
    rm -f "$STATE/marker"
    return 0
  fi
  # Without the right password there is no way in. The line about it says so, and a later check cleans up.
  grep -q 'password authentication failed' "$error"
}

# The net: the note says which snapshot, port and groups the learner's database had, and whether it was public. It is there only
# from just before the attempt until the emulator has refused it.
database_back() {
  local net port groups public status
  local -a list
  [ -f "$STATE/net" ] || return 0
  read -r net port groups public <"$STATE/net"
  if [[ ! $net =~ ^devlab-check-net-[0-9a-f]{10}$ || ! $port =~ ^[0-9]{2,5}$ || ! $groups =~ ^sg-[0-9a-f]+(,sg-[0-9a-f]+)*$ ]]; then
    return 1
  fi
  # One that is just going has to be gone first.
  devlab_cloud_until 60 db_settled || return 1
  databases net-databases || return 1
  read -r status _ < <(db_where "$DB" <"$DIR/net-databases")
  if [ -z "${status:-}" ]; then
    IFS=, read -ra list <<<"$groups"
    devlab_cloud_root rds restore-db-instance-from-db-snapshot --db-instance-identifier "$DB" --db-snapshot-identifier "$net" \
      --port "$port" --vpc-security-group-ids "${list[@]}" >/dev/null 2>&1 || return 1
    devlab_cloud_until 90 db_is available "$DB" || return 1
    # A restored one is public and not protected, unless somebody says more.
    if [ "$public" = true ]; then public=--publicly-accessible; else public=--no-publicly-accessible; fi
    devlab_cloud_root rds modify-db-instance --db-instance-identifier "$DB" --deletion-protection "$public" >/dev/null 2>&1 || return 1
  fi
  rm -f "$STATE/net"
}
db_settled() { databases settled && [[ "$(db_where "$DB" <"$DIR/settled")" != deleting* ]]; }

cleanup() {
  local rc=0 pid
  wait
  # The servers that the check has started.
  go devlab_cloud_check_back ec2
  pid=$!
  # The learner's database first: when it comes back from the net, the check's product comes along. And the net goes only when
  # the database is there for sure.
  if database_back; then
    marker_back || rc=1
    devlab_cloud_check_back rds || rc=1
  else
    rc=1
  fi
  wait "$pid" || rc=1
  return "$rc"
}

# --- Is the cloud there? ---

# After a restart Docker may still be on its way.
if [ "$(systemctl is-active docker)" = activating ]; then devlab_cloud_until 60 systemctl is-active --quiet docker; fi
if ! systemctl is-active --quiet docker || ! devlab_cloud_until 60 devlab_cloud_services_ok; then
  check "the cloud answers" false
  if ! systemctl is-active --quiet docker; then
    info "Docker doesn't run in this VM, and the cloud runs in it: sudo systemctl start docker"
  elif [ -z "$(docker ps -q --filter 'name=^/floci$')" ]; then
    info "The emulator of the cloud doesn't run: docker ps -a, then sudo docker start floci"
  else
    info "The emulator of the cloud doesn't answer as it should. If it stays like this, click Reset."
  fi
  finish
fi
devlab_cloud_alone
if [ "$(wc -l 2>/dev/null <"$STATE/vouchers")" != 120 ] || [ ! -s "$STATE/shop-db.sh" ] || [ ! -s "$STATE/password" ]; then
  check "the check has its notes from the start of the lab" false
  info "They are gone, and without them nothing can be compared. Click Reset."
  finish
fi
# shellcheck source=/dev/null
source "$STATE/shop-db.sh"
DIR=$(devlab_cloud_temp folder) || exit 1
if ! cleanup; then
  check "an earlier, interrupted check is cleaned up" false
  info "The emulator didn't answer, or another psql is still open in the middle of a transaction. Close it, and check again in a moment."
  finish
fi
trap 'cleanup || info "The check could not remove everything it has made (devlab-check-…). The next check does it first."; rm -rf "${DEVLAB_CLOUD_WORK:?}"' EXIT
trap 'exit 1' INT TERM HUP

# --- What is there ---

NUMBER=$(devlab_cloud_random 5)
NAME=devlab-check-$NUMBER
# After a restart of the VM the servers and the database need a moment.
devlab_cloud_until 40 devlab_cloud_machines_ok 0
db_quiet() { databases databases && [[ ! "$(db_where "$DB" <"$DIR/databases")" =~ ^(creating|modifying|backing-up|rebooting|starting)\  ]]; }
go ask snapshots rds describe-db-snapshots
go ask groups ec2 describe-security-groups
go ask versions ec2 describe-launch-template-versions --launch-template-name shop
# The check's own servers aren't meant: the template may give them the name, too.
named() {
  devlab_cloud_root ec2 describe-instances --filters Name=tag:Name,Values=shop-1 \
    Name=instance-state-name,Values=pending,running,stopping,stopped --output json 2>/dev/null |
    jq '[.Reservations[].Instances[] | select((.Tags // []) | any(.Key == "devlab-check") | not)]' >"$DIR/named" 2>/dev/null
  # One that is just starting: once more.
  ! grep -q '"Name": "pending"' "$DIR/named"
}
devlab_cloud_until 15 named
devlab_cloud_until 60 db_quiet
wait

# For a template that isn't there AWS has an error, and the emulator an empty list.
case "$(of versions '.LaunchTemplateVersions | length')" in
  "") if [[ "$(devlab_cloud_error "$DIR/versions-error")" == InvalidLaunchTemplate* ]]; then TEMPLATE=no; else TEMPLATE=unknown; fi ;;
  0) TEMPLATE=no ;;
  *) TEMPLATE=yes ;;
esac
DEFAULT=$(of versions '.LaunchTemplateVersions[] | select(.DefaultVersion) | .VersionNumber')
NEWEST=$(of versions '[.LaunchTemplateVersions[].VersionNumber] | max')
IMAGE=$(of versions '.LaunchTemplateVersions[] | select(.DefaultVersion) | .LaunchTemplateData.ImageId // empty' | plain 100)
OLD_DEFAULT=""
if [ "$DEFAULT" != "$NEWEST" ]; then
  OLD_DEFAULT=" The template's default is version $DEFAULT, and the newest is $NEWEST. If that is the good one: aws ec2 modify-launch-template --launch-template-name shop --default-version $NEWEST"
fi

# --- The database, and the way in ---

read -r STATUS ADDRESS PORT < <(db_where "$DB" <"$DIR/databases")
PASSWORD=$(db_password)
sql() { db_sql "$ADDRESS" "$PORT" "$PASSWORD" "$1"; }
# way_in: looks into the database, until it answers, or refuses. After a restart of the VM that can take a moment.
way_in() {
  FACTS=$(sql "$DB_FACTS" 2>"$DIR/login-error") ||
    grep -qE 'password authentication failed|database "shop" does not exist' "$DIR/login-error"
}
ACCESS="" FACTS="" PRODUCTS="" ORDERS=""
if ! came databases; then
  ACCESS=$BROKEN
elif [ -z "${STATUS:-}" ]; then
  ACCESS="There is no database with the name $DB. What is there? aws rds describe-db-instances --query 'DBInstances[].DBInstanceIdentifier'"
elif [ "$STATUS" != available ]; then
  ACCESS="$DB isn't ready, its status is \"$(plain 30 <<<"$STATUS")\". A new database needs a moment. A stopped one: aws rds start-db-instance"
elif [ -z "$PASSWORD" ]; then
  ACCESS="There is no line DB_PASSWORD=… in ~/shop/db.env. The check needs the password to look into the database."
elif devlab_cloud_until 30 way_in; [ -z "$FACTS" ]; then
  if grep -q 'password authentication failed' "$DIR/login-error"; then
    ACCESS="$DB refuses the user shop with the password from ~/shop/db.env. Both have to be as in this file. A new password: aws rds modify-db-instance --cli-input-json …"
  elif grep -q 'database "shop" does not exist' "$DIR/login-error"; then
    ACCESS="$DB lets the user in, but there is no database with the name shop in it (DBName, when it is made)."
  else
    ACCESS=$BROKEN
  fi
fi
IFS='|' read -r PRODUCTS ORDERS _ <<<"$FACTS"
line "$M_LOGIN" "$ACCESS"

# --- In the background: a new server from the template, and the snapshot in a database of the check's own ---

NEW="" NEW_ERROR=""
if [ -z "$ACCESS" ] && [ "$TEMPLATE" = yes ] && [ "$IMAGE" = "$DEVLAB_CLOUD_AMI" ]; then
  # No version is asked for, so AWS takes the default one, as for everybody who doesn't say more.
  NEW=$(devlab_cloud_root ec2 run-instances --launch-template LaunchTemplateName=shop --count 1 --tag-specifications \
    'ResourceType=instance,Tags=[{Key=devlab-check,Value=yes}]' 'ResourceType=volume,Tags=[{Key=devlab-check,Value=yes}]' \
    --query 'Instances[0].InstanceId' --output text 2>"$DIR/new-error")
  if [[ ! $NEW =~ ^i-[0-9a-f]+$ ]]; then
    NEW=""
    NEW_ERROR=$(devlab_cloud_error "$DIR/new-error")
  fi
fi
STARTED=$(devlab_cloud_uptime)

# The snapshot's database gets a password of the check, because the old one belongs to the learner and may have changed since, and
# the protection for the control. `restored` is the word of vouchers_at, `control` the answer of refuses.
restored() {
  local address port password
  devlab_cloud_root rds restore-db-instance-from-db-snapshot --db-instance-identifier "$NAME" --db-snapshot-identifier "$SNAPSHOT" \
    >/dev/null 2>&1 && devlab_cloud_until 90 db_is available "$NAME" || return 1
  password=$(devlab_cloud_random 16)
  CHECK_PASSWORD=$password jq -n --arg name "$NAME" '{DBInstanceIdentifier: $name, MasterUserPassword: env.CHECK_PASSWORD,
    DeletionProtection: true, ApplyImmediately: true}' >"$DIR/modify.json" || return 1
  DEVLAB_CLOUD_FILES=yes devlab_cloud_root rds modify-db-instance --cli-input-json "file://$DIR/modify.json" >/dev/null 2>&1 || return 1
  devlab_cloud_until 60 db_is available "$NAME" || return 1
  read -r _ address port < <(db_where "$NAME" <"$DIR/is-$NAME")
  devlab_cloud_until 30 db_sql "$address" "$port" "$password" 'select 1' || return 1
  vouchers_at restored-rows "$address" "$port" "$password" >"$DIR/restored"
  refuses "$NAME"
  echo $? >"$DIR/control"
}
read -r S_OWNER S_STATUS < <(of snapshots --arg name "$SNAPSHOT" \
  '.DBSnapshots[]? | select(.DBSnapshotIdentifier == $name) | "\(.DBInstanceIdentifier) \(.Status)"')
[ "${S_STATUS:-}" != available ] || go restored

# --- An order survives its server ---

# server_address <instance id> <until>: the address where a server answers; nothing when AWS doesn't say it until then.
server_address() {
  local address
  while ! address=$(devlab_cloud_address "$1"); do
    [ "$(devlab_cloud_uptime)" -lt "$2" ] || return 0
    sleep 0.5
  done
  echo "$address"
}
# left <until>: the seconds until then, at least 1.
left() { local seconds=$(($1 - $(devlab_cloud_uptime))); echo $((seconds > 1 ? seconds : 1)); }

# at_shop_1: makes the check's order at shop-1. WHY says what is wrong.
at_shop_1() {
  local count running id address status
  count=$(of named length)
  running=$(of named '[.[] | select(.State.Name == "running")] | length')
  if [ -z "$count" ] || [ -z "$running" ]; then WHY=$BROKEN; return; fi
  if [ "$running" = 0 ]; then
    WHY="There is no running server with the name shop-1. The name is the tag Name: aws ec2 run-instances --launch-template LaunchTemplateName=shop --tag-specifications 'ResourceType=instance,Tags=[{Key=Name,Value=shop-1}]'"
    return
  elif [ "$running" -gt 1 ]; then
    WHY="$running running servers have the name shop-1, so nobody knows which one you mean. Terminate the old one: aws ec2 terminate-instances --instance-ids …"
    return
  fi
  id=$(of named '.[] | select(.State.Name == "running") | .InstanceId')
  address=$(exec 9>&-; server_address "$id" $((STARTED + 15)))
  if [ -z "$address" ]; then WHY=$BROKEN; return; fi
  if ! devlab_cloud_until "$(left $((STARTED + 75)))" shop_ready shop-1 "$address"; then
    WHY="The shop on shop-1 isn't ready. Its log says why: ssh $address tail -n 30 /var/log/shop.log"
    return
  fi
  if [ "$PRODUCTS$ORDERS" != tt ]; then
    # Perhaps shop-1 has only now made them.
    IFS='|' read -r PRODUCTS ORDERS _ < <(sql "$DB_FACTS" 2>/dev/null)
  fi
  case "$PRODUCTS$ORDERS" in
    tt) ;;
    *f*)
      WHY="The shop's tables aren't in $DB: no shop has started with this database yet. A server reads its settings from S3, and only when its shop starts. Which ones does it have? ssh $address grep DB_URL /etc/shop.env"
      return
      ;;
    *) WHY=$BROKEN; return ;;
  esac
  # A product that nobody else knows. What is left in a memory of a server can't be cleaned up, so the order is made only when
  # shop-1 shows this product, and so uses this database.
  if ! : >"$STATE/marker"; then WHY=$BROKEN; return; fi
  PRODUCT=$(sql "insert into public.products (name, price_cents, stock) values ('$NAME', $PRICE, $QUANTITY) returning id" 2>/dev/null)
  if [[ ! $PRODUCT =~ ^[0-9]+$ ]]; then WHY=$BROKEN; return; fi
  status=$(shop products "$address" /api/products)
  if [ "$status" != 200 ]; then
    WHY="The shop on shop-1 doesn't show its products (its answer is $status). Its log: ssh $address tail -n 30 /var/log/shop.log"
    return
  elif [ "$(of products --arg name "$NAME" 'any(.[]; .name == $name)')" != true ]; then
    WHY="shop-1 runs, but it doesn't use $DB: a new product there isn't in its list. A server reads its settings from S3, and only when its shop starts. Which ones does it have? ssh $address grep DB_URL /etc/shop.env"
    return
  fi
  status=$(shop order "$address" /api/orders -H 'content-type: application/json' -d "{\"productId\":$PRODUCT,\"quantity\":$QUANTITY}")
  ORDER=$(of order '.id | numbers')
  if [ "$status" != 201 ] || [[ ! $ORDER =~ ^[0-9]+$ ]]; then
    ORDER=""
    WHY="shop-1 shows the products of $DB, but it takes no order (its answer is $status). Its log: ssh $address tail -n 30 /var/log/shop.log"
  elif [ "$(sql "select quantity, total_cents from public.orders where id = $ORDER and product_id = $PRODUCT" 2>/dev/null)" != "$QUANTITY|$((PRICE * QUANTITY))" ]; then
    ORDER=""
    WHY="shop-1 has taken an order of the check, but it isn't in $DB."
  fi
}

# at_the_new: is the order there on the new server?
at_the_new() {
  local address status
  if [ "$TEMPLATE" = unknown ]; then
    WHY=$BROKEN
  elif [ "$TEMPLATE" = no ]; then
    WHY="There is no launch template with the name shop any more. Click Reset, or make it again with ~/shop."
  elif [ "$IMAGE" != "$DEVLAB_CLOUD_AMI" ]; then
    WHY="The template (version $DEFAULT, its default) has the image \"$IMAGE\". It has to be $DEVLAB_CLOUD_AMI."
  elif [ -z "$NEW" ]; then
    WHY=$BROKEN
    [ -z "$NEW_ERROR" ] || WHY="AWS starts no server from the template: $NEW_ERROR. Try it: aws ec2 run-instances --launch-template LaunchTemplateName=shop"
  fi
  [ -z "$WHY" ] || return
  address=$(exec 9>&-; server_address "$NEW" $((STARTED + 60)))
  if [ -z "$address" ]; then WHY=$BROKEN; return; fi
  if ! devlab_cloud_until "$(left $((STARTED + 120)))" shop_ready new "$address"; then
    WHY="The shop doesn't start on a new server from the template, while it runs on shop-1. Are the settings in S3 still good? Start a server yourself, and look into its /var/log/shop.log.$OLD_DEFAULT"
    return
  fi
  status=$(shop found "$address" "/api/orders/$ORDER")
  if [ "$status" = 200 ] && [ "$(of found --argjson product "$PRODUCT" --argjson quantity "$QUANTITY" --argjson total "$((PRICE * QUANTITY))" \
    '.productId == $product and .quantity == $quantity and .totalCents == $total')" = true ]; then
    return
  elif [[ $status =~ ^(200|404)$ ]]; then
    WHY="A new server from the template doesn't know an order that shop-1 has just taken. So it doesn't use $DB. Its settings come from S3: aws s3 cp s3://acme-shop-settings/shop.env -$OLD_DEFAULT"
  else
    WHY="A new server from the template answers with $status when it is asked for an order. Start one yourself, and look into its /var/log/shop.log.$OLD_DEFAULT"
  fi
}

PRICE=$((RANDOM % 900 + 100)) QUANTITY=$((RANDOM % 90 + 10)) PRODUCT="" ORDER=""
if [ -n "$ACCESS" ]; then
  later "whether an order survives its server. First the check has to get into $DB."
else
  WHY=""
  at_shop_1
  [ -n "$WHY" ] || at_the_new
  line "$M_SURVIVES" "$WHY"
fi

# --- The snapshot ---

wait
if ! came snapshots; then
  WHY=$BROKEN
elif [ -z "${S_OWNER:-}" ]; then
  WHY="There is no snapshot with the name $SNAPSHOT. aws rds create-db-snapshot"
elif [ "$S_STATUS" != available ]; then
  WHY="The snapshot $SNAPSHOT isn't ready, its status is \"$(plain 30 <<<"$S_STATUS")\". Check again in a moment."
else
  case "$(cat "$DIR/restored" 2>/dev/null)" in
    good) WHY="" ;;
    none) WHY="The check has restored the snapshot, and there is no table vouchers in it. It was taken before you loaded ~/shop/vouchers.sql, or of another database. Delete it, and take it again when the table is there." ;;
    short | changed | nokey) WHY="The check has restored the snapshot, and the table vouchers in it isn't the one from ~/shop/vouchers.sql." ;;
    *) WHY=$BROKEN ;;
  esac
fi
line "$M_SNAPSHOT" "$WHY"

# --- After Friday ---

BEFORE_FRIDAY=""
if [ ! -e "$STATE/friday-done" ]; then
  BEFORE_FRIDAY="Friday hasn't happened yet. When your snapshot is there, run ~/friday.sh"
  [ ! -e "$STATE/friday-plan" ] || BEFORE_FRIDAY="Friday was interrupted, or something was missing. Run ~/friday.sh again."
fi
if [ -n "$ACCESS" ]; then
  later "the vouchers and the orders in $DB. First the check has to get into it."
elif [ -n "$BEFORE_FRIDAY" ]; then
  line "$M_VOUCHERS" "$BEFORE_FRIDAY"
  line "$M_ORDERS" "$BEFORE_FRIDAY"
else
  case "$(vouchers_at real-rows "$ADDRESS" "$PORT" "$PASSWORD")" in
    good) WHY="" ;;
    none) WHY="There is no table vouchers in $DB." ;;
    short) WHY="The table vouchers is there, but it has $(wc -l <"$DIR/real-rows") rows. There were $(wc -l <"$STATE/vouchers")." ;;
    changed) WHY="The table vouchers is there, but it isn't as before: other rows, or other columns. Compare it with the one in the restored database." ;;
    nokey) WHY="All rows are back, but code isn't the primary key of the table. Without it the same code can come in twice. Look: \\d vouchers, in both databases." ;;
    locked) WHY=$LOCKED ;;
    *) WHY=$BROKEN ;;
  esac
  line "$M_VOUCHERS" "$WHY"

  WHY=""
  LIST=$(cut -d'|' -f1 "$STATE/friday-orders" 2>/dev/null | paste -sd,)
  if [[ ! $LIST =~ ^[0-9]+,[0-9]+,[0-9]+$ ]]; then
    WHY="The check's notes about Friday are gone. Click Reset."
  elif ! sql "$DB_ORDERS where id in ($LIST) order by id" >"$DIR/orders" 2>"$DIR/orders-error"; then
    WHY=$BROKEN
    if grep -q 'timeout' "$DIR/orders-error"; then WHY=$LOCKED; fi
    if grep -q 'does not exist' "$DIR/orders-error"; then WHY="The table orders in $DB is gone, or it isn't the shop's any more."; fi
  elif ! cmp -s "$DIR/orders" "$STATE/friday-orders"; then
    FOUND=$(wc -l <"$DIR/orders")
    if [ "$FOUND" = 3 ]; then
      WHY="The orders of Friday (${LIST//,/, }) are there, but they aren't as they were."
    else
      WHY="Only $FOUND of the three orders of Friday (${LIST//,/, }) are in $DB. They came after the snapshot, so a database made from the snapshot doesn't have them."
    fi
  fi
  line "$M_ORDERS" "$WHY"
fi

# --- Deleting ---

# try_delete: the net, and then the attempt; 0 refused, 1 allowed, 2 nobody knows. As long as the note is there, cleanup looks
# whether the database has to come back.
try_delete() {
  local net=devlab-check-net-$NUMBER about rc
  about=$(of now --arg name "$DB" '.DBInstances[] | select(.DBInstanceIdentifier == $name)
    | "\(.Endpoint.Port) \([.VpcSecurityGroups[].VpcSecurityGroupId] | join(",")) \(.PubliclyAccessible)"')
  [[ $about =~ ^[0-9]+\ sg-[0-9a-f,sg-]+\ (true|false)$ ]] || return 2
  devlab_cloud_root rds create-db-snapshot --db-instance-identifier "$DB" --db-snapshot-identifier "$net" >/dev/null 2>&1 || return 2
  devlab_cloud_until 60 net_ready "$net" || return 2
  echo "$net $about" >"$STATE/net.new" && mv "$STATE/net.new" "$STATE/net" || return 2
  refuses "$DB"
  rc=$?
  [ "$rc" != 0 ] || rm -f "$STATE/net"
  return "$rc"
}
net_ready() {
  [ "$(devlab_cloud_root rds describe-db-snapshots --db-snapshot-identifier "$1" --query 'DBSnapshots[0].Status' --output text 2>/dev/null)" = available ]
}

# The setting as it is now.
SETTING=""
if databases now; then
  SETTING=$(of now --arg name "$DB" '.DBInstances[] | select(.DBInstanceIdentifier == $name) | .DeletionProtection')
fi
if [ "$SETTING" = false ]; then
  line "$M_DELETE" "The protection is off, so one wrong command deletes the database. (The check hasn't tried it.) The setting is called DeletionProtection."
elif [ "${STATUS:-}" != available ]; then
  later "whether $DB can be deleted. First it has to be there, and to run."
elif [ "$SETTING" = true ] && came snapshots && [ "${S_STATUS:-}" != available ]; then
  later "whether $DB can be deleted. The check tries that first with a copy from your snapshot $SNAPSHOT."
elif [ "$SETTING" != true ] || [ "$(cat "$DIR/control" 2>/dev/null)" != 0 ]; then
  line "$M_DELETE" "$BROKEN"
else
  try_delete
  case $? in
    0) line "$M_DELETE" "" ;;
    1)
      line "$M_DELETE" "$BROKEN"
      info "The emulator has deleted $DB although it was protected. That is its mistake, not yours. The check now brings it back from a snapshot of a moment ago."
      ;;
    *) line "$M_DELETE" "$BROKEN" ;;
  esac
fi

# --- Who may go to the database, as written ---

# "good", "closed" (nothing lets the shop in), or "foreign <rule>": the first rule for somebody else. An error when a group isn't
# in the list: then nobody knows its rules.
RULES='
def list: if type == "array" then . else [] end;
($databases[0].DBInstances[] | select(.DBInstanceIdentifier == $name)) as $database
| $groups[0].SecurityGroups as $all
| ($database.VpcSecurityGroups | map(.VpcSecurityGroupId)) as $mine
| ($all | map({(.GroupId): .GroupName}) | add) as $names
| ($all | map(select(.GroupName == "shop-web") | .GroupId)) as $web
| if ($mine | length) == 0 or any($mine[]; $names[.] == null) then error("a group is missing") else . end
| [$all[] | select(.GroupId | IN($mine[])) | .GroupName as $group | .IpPermissions[] as $rule
    | ($rule | (.UserIdGroupPairs | list | map(.GroupId)) + (.IpRanges | list | map(.CidrIp)) + (.Ipv6Ranges | list | map(.CidrIpv6))
        + (.PrefixListIds | list | map(.PrefixListId)))[] as $source
    | {$group, $source, all: ($rule.IpProtocol == "-1"), protocol: $rule.IpProtocol, from: $rule.FromPort, to: $rule.ToPort}] as $rules
| first($rules[] | select(.source | IN($web[]) | not)
    | "foreign " + (if .all then "everything" else "\(.protocol) \([.from, .to] | unique | map(tostring) | join("-"))" end)
      + " from " + (if $names[.source] then "the group " + $names[.source] else .source end) + " (in the group " + .group + ")")
  // (if any($rules[]; .all or (.protocol == "tcp" and any((5432, $database.Endpoint.Port) as $port | .from <= $port and .to >= $port; .)))
      then "good" else "closed" end)'
if ! came databases || ! came groups; then
  line "$M_GROUP" "$BROKEN"
elif [ -z "${STATUS:-}" ]; then
  later "who may go to $DB. First it has to be there."
else
  ANSWER=$(jq -n -r --slurpfile databases "$DIR/databases" --slurpfile groups "$DIR/groups" --arg name "$DB" "$RULES" 2>/dev/null | plain 200)
  case "$ANSWER" in
    good) WHY="" ;;
    closed) WHY="No rule in the security group of $DB lets in the group shop-web on port 5432. On the real AWS the shop would wait for its database for ever." ;;
    foreign\ *) WHY="A rule lets in others, too: ${ANSWER#foreign }. Only the group shop-web needs the database." ;;
    *) WHY=$BROKEN ;;
  esac
  if [ -z "$WHY" ]; then
    case "$(of databases --arg name "$DB" '.DBInstances[] | select(.DBInstanceIdentifier == $name) | .PubliclyAccessible')" in
      false) ;;
      true) WHY="The rules are good, but $DB has an address on the internet (PubliclyAccessible is true). A database for the shop's servers needs none." ;;
      *) WHY=$BROKEN ;;
    esac
  fi
  line "$M_GROUP" "$WHY"
fi

# --- The password ---

# has_secret: is one of the passwords in the text on stdin?
SECRETS=("$PASSWORD" "$(cat "$STATE/password")")
has_secret() {
  local text entry
  text=$(cat)
  for entry in "${SECRETS[@]}"; do [[ -n $entry && $text == *"$entry"* ]] && return 0; done
  return 1
}
# look: stdin is user data as AWS gives it, base64. 0: a password is in it, 1: none, 2: nobody can say. As in 6.2.
# The emulator and cloud-init unpack what is packed again (gzip, base64), so this does it too, layer by layer: the emulator
# goes 5 deep. What a script puts together by itself isn't seen here.
look() {
  local data=$DIR/layer text
  head -c 1000001 >"$data"
  for _ in 1 2 3 4 5 6 7; do
    [ "$(stat -c %s "$data")" -le 1000000 ] || return 2
    ! tr -d '\0' <"$data" | has_secret || return 0
    if [ "$(head -c 2 "$data" | od -An -tx1 | tr -d ' ')" = 1f8b ]; then
      gzip -dc <"$data" 2>/dev/null | head -c 1000001 >"$data.next"
    else
      text=$(tr -d ' \t\r\n\0' <"$data")
      # Base64 without its padding is taken as well.
      case $((${#text} % 4)) in 2) text+="==" ;; 3) text+="=" ;; esac
      [ -n "$text" ] || return 1
      base64 -d <<<"$text" >"$data.next" 2>/dev/null || return 1
    fi
    mv "$data.next" "$data"
  done
  return 2
}
if [ "$TEMPLATE" = unknown ]; then
  line "$M_SECRET" "$BROKEN"
elif [ "$TEMPLATE" = no ]; then
  later "whether somebody finds the password. First there has to be a template."
else
  WHY="" LOOKED=0
  while read -r version text; do
    [ -n "$version" ] || continue
    LOOKED=$((LOOKED + 1))
    look <<<"$text"
    case $? in
      0) WHY="Version $version of the template shop has the password in its user data, and everybody who may read templates sees it. It belongs into the settings in S3. Make a version without it, make that one the default, and delete this one." ;;
      1) continue ;;
      *) WHY="The user data in version $version of the template is packed so often, or is so big, that the check can't look into it. Give the script itself, as base64 once." ;;
    esac
    break
  done < <(of versions '.LaunchTemplateVersions[] | "\(.VersionNumber) \(.LaunchTemplateData.UserData // "")"')
  if [ -z "$WHY" ] && [ "$LOOKED" != "$(of versions '.LaunchTemplateVersions | length')" ]; then WHY=$BROKEN; fi
  if [ -z "$WHY" ]; then
    case "$(devlab_cloud_http "$SETTINGS_URL")" in
      403 | 404) ;;
      2*) WHY="Everybody in the world can read the settings with the password, without any key: curl $SETTINGS_URL. Who has opened the bucket acme-shop-settings?" ;;
      *) WHY=$BROKEN ;;
    esac
  fi
  line "$M_SECRET" "$WHY"
fi

# --- Only a word ---

COPIES=$(of databases --arg name "$DB" '[.DBInstances[].DBInstanceIdentifier | select(. != $name and (startswith("devlab-check-") | not))] | join(", ")' | plain 200)
[ -z "$COPIES" ] || info "There is another database: $COPIES. On the real AWS it costs as much as the first one, every hour. Delete it when you don't need it any more."

end
