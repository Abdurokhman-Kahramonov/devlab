#!/usr/bin/env bash
# Lab 6.4 (cloud): an empty account in the emulator, and in it Acme's shop, whose orders are only in the memory of its server: the
# launch template `shop`, whose servers read their settings from the private bucket `acme-shop-settings` with their role, and one
# running server, `shop-1`. The learner is the user `builder`. In ~/shop are the names and the password for the database that the
# learner will make, the settings and the vouchers; ~/friday.sh is the accident (files/friday.sh). Password and vouchers are new at
# every setup. ~/practice is for the tutorial.
# The packet filter is off: it covers only machines, never a database (D86), so the lab's group is read and not tried.
# What the story says is proved at the end: an order that one server has isn't there on another one.
# Safe to run more than once.
set -euo pipefail
# shellcheck source=/dev/null
source /opt/devlab/lib/cloud.sh

STATE=/var/lib/devlab/6.4-managed-database
HOME_DIR=/home/learner
BUCKET=acme-shop-settings

fail() { echo "This lab didn't come up as it should: $1" >&2; exit 1; }

# As in 6.1 to 6.3: everything that is written into the learner's home below is deleted first (~/.aws by devlab_cloud_start). `rm`
# takes a link away and not what it leads to, so root writes only into new files.
rm -rf "$STATE" "$HOME_DIR/shop" "$HOME_DIR/practice" "$HOME_DIR/friday.sh"
rm -f "$HOME_DIR"/.ssh/{config,acme}
echo "Starting an empty cloud..."
devlab_cloud_start

echo "Making the user builder..."
umask 077
install -d -m 700 "$STATE"
install -d -o learner -g learner -m 700 "$HOME_DIR/.aws" "$HOME_DIR/.ssh"
role_arn=arn:aws:iam::$DEVLAB_CLOUD_ACCOUNT:role/shop-server
devlab_cloud_root iam create-user --user-name builder >/dev/null
devlab_cloud_root iam put-user-policy --user-name builder --policy-name builder --policy-document "$(jq -n \
  --arg bucket "arn:aws:s3:::$BUCKET" --arg role "$role_arn" '{Version: "2012-10-17", Statement: [
    {Effect: "Allow", Action: ["rds:*", "ec2:*"], Resource: "*"},
    {Effect: "Allow", Action: "s3:ListBucket", Resource: $bucket},
    {Effect: "Allow", Action: ["s3:GetObject", "s3:PutObject", "s3:DeleteObject"], Resource: ($bucket + "/*")},
    {Effect: "Allow", Action: "iam:PassRole", Resource: $role}]}')"
devlab_cloud_root iam create-access-key --user-name builder --output json |
  jq -r '.AccessKey | "[default]\naws_access_key_id = \(.AccessKeyId)\naws_secret_access_key = \(.SecretAccessKey)"' \
    >"$HOME_DIR/.aws/credentials"

echo "Making the shop's settings, and the role that reads them..."
mkdir -p "$HOME_DIR/shop"
cat >"$HOME_DIR/shop/shop.env" <<'END'
# The settings of the shop. Every server reads them when its shop starts, from s3://acme-shop-settings/shop.env
# (This file here is only your copy.) One NAME=value on each line.
# The shop knows LOG_FORMAT, and for a database DB_URL (jdbc:postgresql://ADDRESS:PORT/NAME), DB_USER and DB_PASSWORD.
# Without a DB_URL it keeps the products and the orders in its memory.
LOG_FORMAT=plain
END
devlab_cloud_root s3api create-bucket --bucket "$BUCKET" >/dev/null
devlab_cloud_root s3 cp --quiet - "s3://$BUCKET/shop.env" <"$HOME_DIR/shop/shop.env"
devlab_cloud_root iam create-role --role-name shop-server --assume-role-policy-document \
  '{"Version":"2012-10-17","Statement":[{"Effect":"Allow","Principal":{"Service":"ec2.amazonaws.com"},"Action":"sts:AssumeRole"}]}' >/dev/null
devlab_cloud_root iam put-role-policy --role-name shop-server --policy-name read-settings --policy-document "$(jq -n \
  --arg file "arn:aws:s3:::$BUCKET/shop.env" \
  '{Version: "2012-10-17", Statement: [{Effect: "Allow", Action: "s3:GetObject", Resource: $file}]}')"
devlab_cloud_root iam create-instance-profile --instance-profile-name shop-server >/dev/null
devlab_cloud_root iam add-role-to-instance-profile --instance-profile-name shop-server --role-name shop-server

echo "Making the shop's template, and starting two servers from it..."
# This VM's own address in the network of the servers: for them the learner's laptop.
laptop=$(ip -4 -o addr show to "$DEVLAB_CLOUD_SUBNET" | awk '{ sub("/.*", "", $4); print $4; exit }')
[[ $laptop =~ ^[0-9.]+$ ]] || fail "this VM has no address in the servers' network."
group=$(devlab_cloud_group shop-web 22 --cidr "$laptop/32" 8080 --cidr 0.0.0.0/0)
ssh-keygen -q -t ed25519 -N '' -C acme -f "$STATE/acme" </dev/null
DEVLAB_CLOUD_FILES=yes devlab_cloud_root ec2 import-key-pair --key-name acme \
  --public-key-material "fileb://$STATE/acme.pub" >/dev/null
jq -n --arg group "$group" --arg image "$DEVLAB_CLOUD_AMI" --rawfile script files/shop-server.sh \
  '{ImageId: $image, InstanceType: "t3.small", KeyName: "acme", SecurityGroupIds: [$group],
    IamInstanceProfile: {Name: "shop-server"}, UserData: ($script | @base64)}' >"$STATE/template.json"
DEVLAB_CLOUD_FILES=yes devlab_cloud_root ec2 create-launch-template --launch-template-name shop \
  --launch-template-data "file://$STATE/template.json" >/dev/null
rm -f "$STATE/template.json"
# server <name>: a new server from the template; prints its id.
server() {
  devlab_cloud_root ec2 run-instances --launch-template LaunchTemplateName=shop \
    --tag-specifications "ResourceType=instance,Tags=[{Key=Name,Value=$1}]" --query 'Instances[0].InstanceId' --output text
}
shop=$(server shop-1)
other=$(server shop-test)

echo "Writing ~/shop and ~/friday.sh..."
# The password goes through a pipe and into files, never into a command line. The learner's copy can change; the check reads that one.
devlab_cloud_random 16 >"$STATE/password"
{
  echo "# The names for the shop's new database, and its password. (Nodira)"
  echo "DB_INSTANCE=acme-shop"
  echo "DB_NAME=shop"
  echo "DB_USER=shop"
  echo "DB_PASSWORD=$(cat "$STATE/password")"
} >"$HOME_DIR/shop/db.env"

# The vouchers: the check's list, "<code>|<percent>|<customer>|<valid until>", and the same as a file for psql.
customers=(Aziza Bekzod Dilnoza Elyor Feruza Gulnora Husan Iroda Jasur Kamola Lola Malika Nigora Otabek Parvina Rustam Sardor Umida)
hex=$(devlab_cloud_random 360)
for number in $(seq 120); do
  printf 'ACME-%s%03d|%s|%s|2027-%02d-%02d\n' "${hex:$((number * 6 - 6)):6}" "$number" "$((RANDOM % 6 * 5 + 5))" \
    "${customers[RANDOM % ${#customers[@]}]}" "$((RANDOM % 12 + 1))" "$((RANDOM % 28 + 1))"
done | LC_ALL=C sort >"$STATE/vouchers"
{
  cat <<'END'
-- The vouchers of the big sale on Friday, for the shop's database. Load this file once, with psql.
\set ON_ERROR_STOP on
-- Before "begin": in a psql that stays open, an error after it would leave a transaction behind that takes no more commands.
do $$ begin
  if to_regclass('public.products') is null then
    raise exception 'the tables of the shop are not in this database. Let the shop start with it first, then load this file.';
  elsif to_regclass('public.vouchers') is not null then
    raise exception 'the table vouchers is already in this database. Drop it first if you want to load it again.';
  end if;
end $$;
begin;
create table public.vouchers (
  code        text    primary key,
  percent     integer not null,
  customer    text    not null,
  valid_until date    not null
);
insert into public.vouchers (code, percent, customer, valid_until) values
END
  awk -F'|' '{ printf "%s  ('\''%s'\'', %s, '\''%s'\'', '\''%s'\'')", (NR > 1 ? ",\n" : ""), $1, $2, $3, $4 } END { print ";" }' "$STATE/vouchers"
  cat <<'END'
-- When it was loaded. ~/friday.sh compares this with the time of your snapshot.
do $$ begin
  execute format('comment on table public.vouchers is %L',
    'loaded ' || to_char(clock_timestamp() at time zone 'UTC', 'YYYY-MM-DD"T"HH24:MI:SS.US"Z"'));
end $$;
commit;
\echo The table vouchers is there.
END
} >"$HOME_DIR/shop/vouchers.sql"

# The accident runs as root, because it keeps notes for the check.
install -m 600 files/shop-db.sh "$STATE/shop-db.sh"
install -m 700 files/friday.sh "$STATE/friday"
cat >"$HOME_DIR/friday.sh" <<END
#!/usr/bin/env bash
# The big sale on Friday, and what goes wrong on it. It comes only once. First it looks whether you have everything that you will need
# afterwards; if something is missing, it says so and changes nothing.
exec sudo $STATE/friday
END

echo "# Made by the lab. The servers of this lab are made new all the time and get used addresses again, so their host keys
# aren't compared here. At work, never switch that off.
Host 10.250.60.*
  User root
  IdentityFile ~/.ssh/acme
  StrictHostKeyChecking no
  UserKnownHostsFile /dev/null
  LogLevel ERROR
  ConnectTimeout 5" >"$HOME_DIR/.ssh/config"
cp "$STATE/acme" "$HOME_DIR/.ssh/acme"

echo "Looking whether an order is really gone with its server..."
# api <server id> <path> [curl arguments...]: a request to the shop on this server.
api() {
  local address
  address=$(devlab_cloud_address "$1") || return 1
  curl -q -fs -m 10 --proto '=http' --noproxy '*' "${@:3}" "http://$address:8080$2"
}
for id in "$shop" "$other"; do
  devlab_cloud_until 120 api "$id" /actuator/health/readiness || fail "the shop doesn't start on a server from the template."
done
order=$(api "$other" /api/orders -H 'content-type: application/json' -d '{"productId":1,"quantity":2}' | jq -r .id)
[[ $order =~ ^[0-9]+$ ]] || fail "the shop takes no order."
api "$other" "/api/orders/$order" >/dev/null || fail "the shop doesn't find its own order."
answer=$(devlab_cloud_http "http://$(devlab_cloud_address "$shop"):8080/api/orders/$order")
[ "$answer" = 404 ] || fail "shop-1 should not know the order of the other server, but it answers with $answer."
devlab_cloud_root ec2 terminate-instances --instance-ids "$other" >/dev/null

umask 022
install -d -m 755 "$HOME_DIR/practice"
install -m 644 files/tea-db.json files/tea.sql "$HOME_DIR/practice/"
chmod 755 "$HOME_DIR/friday.sh"
chown -R learner:learner "$HOME_DIR"/{.aws,shop,practice,friday.sh} "$HOME_DIR"/.ssh/{config,acme}
echo "Lab ready: Acme's shop sells, and forgets every order when its server goes."
