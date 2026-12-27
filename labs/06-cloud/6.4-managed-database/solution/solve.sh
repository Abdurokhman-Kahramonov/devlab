#!/usr/bin/env bash
# Lab 6.4: solves the lab as `learner` would, without questions. Safe to run more than once, also after it was cut off.
set -euo pipefail
cd /
runuser -l learner -c 'bash -s' <<'LEARNER'
set -euo pipefail
export AWS_ENDPOINT_URL=http://localhost:4566 AWS_REGION=us-east-1 AWS_PAGER=""
umask 077
work=$(mktemp -d)
trap 'rm -rf "$work"' EXIT
have() { "$@" >/dev/null 2>&1; }
value() { sed -n "s/^$1=//p" ~/shop/db.env; }
DB_PASSWORD=$(value DB_PASSWORD)
export DB_PASSWORD PGPASSWORD=$DB_PASSWORD PGCONNECT_TIMEOUT=5
db=$(value DB_INSTANCE)
copy=acme-shop-copy

# available <database>: waits until it runs and answers. (`aws rds wait` looks only every 30 seconds.)
available() {
  for _ in $(seq 120); do
    [ "$(aws rds describe-db-instances --db-instance-identifier "$1" --query 'DBInstances[0].DBInstanceStatus' --output text 2>/dev/null)" = available ] &&
      have sql "$1" -c 'select 1' && return
    sleep 1
  done
  echo "The database $1 doesn't start." >&2
  exit 1
}
# where <database>: "<address> <port>"
where() {
  aws rds describe-db-instances --db-instance-identifier "$1" --query 'DBInstances[0].Endpoint.[Address,Port]' --output text | tr '\t' ' '
}
# sql <database> <psql arguments...>
sql() {
  local address port
  read -r address port < <(where "$1")
  psql -X -q -v ON_ERROR_STOP=1 -h "$address" -p "$port" -U shop -d shop "${@:2}"
}

# The security group: only the shop's servers.
web=$(aws ec2 describe-security-groups --group-names shop-web --query 'SecurityGroups[0].GroupId' --output text)
group=$(aws ec2 describe-security-groups --filters Name=group-name,Values=shop-db --query 'SecurityGroups[0].GroupId' --output text)
if [ "$group" = None ]; then
  group=$(aws ec2 create-security-group --group-name shop-db --description "the shop's database" --query GroupId --output text)
fi
rules=$(aws ec2 describe-security-groups --group-ids "$group" --query 'length(SecurityGroups[0].IpPermissions)' --output text)
if [ "$rules" = 0 ]; then
  aws ec2 authorize-security-group-ingress --group-id "$group" --protocol tcp --port 5432 --source-group "$web" >/dev/null
fi

# The database. The password is in a file, not on the command line.
if ! have aws rds describe-db-instances --db-instance-identifier "$db"; then
  jq -n --arg group "$group" --arg db "$db" '{DBInstanceIdentifier: $db, Engine: "postgres", EngineVersion: "17",
    DBInstanceClass: "db.t3.micro", AllocatedStorage: 20, DBName: "shop", MasterUsername: "shop",
    MasterUserPassword: env.DB_PASSWORD, VpcSecurityGroupIds: [$group], PubliclyAccessible: false,
    BackupRetentionPeriod: 7}' >"$work/database.json"
  aws rds create-db-instance --cli-input-json "file://$work/database.json" >/dev/null
fi
available "$db"

# The shop's settings, and a new shop-1.
read -r address port < <(where "$db")
{
  grep -v '^DB_' ~/shop/shop.env
  echo "DB_URL=jdbc:postgresql://$address:$port/shop"
  echo "DB_USER=shop"
  echo "DB_PASSWORD=$DB_PASSWORD"
} >"$work/shop.env"
cat "$work/shop.env" >~/shop/shop.env
aws s3 cp --quiet ~/shop/shop.env s3://acme-shop-settings/shop.env
if [ "$(sql "$db" -Atc "select to_regclass('public.orders') is not null")" = f ]; then
  for id in $(aws ec2 describe-instances --filters Name=tag:Name,Values=shop-1 Name=instance-state-name,Values=pending,running \
    --query 'Reservations[].Instances[].InstanceId' --output text); do
    [ "$id" = None ] || aws ec2 terminate-instances --instance-ids "$id" >/dev/null
  done
  aws ec2 run-instances --launch-template LaunchTemplateName=shop \
    --tag-specifications 'ResourceType=instance,Tags=[{Key=Name,Value=shop-1}]' >/dev/null
  for _ in $(seq 120); do
    [ "$(sql "$db" -Atc "select to_regclass('public.orders') is not null")" = f ] || break
    sleep 1
  done
fi

# The vouchers, the snapshot, and Friday. After Friday the file is gone.
if [ -e ~/shop/vouchers.sql ]; then
  if [ "$(sql "$db" -Atc "select to_regclass('public.vouchers') is not null")" = f ]; then
    sql "$db" -f ~/shop/vouchers.sql
  fi
  if ! have aws rds describe-db-snapshots --db-snapshot-identifier before-friday; then
    aws rds create-db-snapshot --db-instance-identifier "$db" --db-snapshot-identifier before-friday >/dev/null
  fi
  # Without this script as its input: the rest of it would be gone.
  ~/friday.sh </dev/null
fi

# The table back, out of a copy.
if [ "$(sql "$db" -Atc "select to_regclass('public.vouchers') is not null")" = f ]; then
  if ! have aws rds describe-db-instances --db-instance-identifier "$copy"; then
    aws rds restore-db-instance-from-db-snapshot --db-instance-identifier "$copy" --db-snapshot-identifier before-friday \
      --vpc-security-group-ids "$group" --no-publicly-accessible >/dev/null
  fi
  available "$copy"
  # After a cut this copy may still be filling: it is available before its rows are in. The primary key comes after the rows. Until
  # then there is no table, or for a moment not even the database, and so no answer.
  for _ in $(seq 60); do
    [ "$(sql "$copy" -Atc "select count(*) from pg_constraint where conrelid = to_regclass('public.vouchers') and contype = 'p'" 2>/dev/null)" != 1 ] || break
    sleep 1
  done
  sql "$copy" -c "\\copy public.vouchers to '$work/vouchers.csv' csv"
  # One transaction: after an error halfway there would be a table without its rows.
  sql "$db" -1 -c 'create table public.vouchers (code text primary key, percent integer not null, customer text not null, valid_until date not null)' \
    -c "\\copy public.vouchers from '$work/vouchers.csv' csv"
fi

# The protection, and the copy isn't needed any more.
aws rds modify-db-instance --db-instance-identifier "$db" --deletion-protection --apply-immediately >/dev/null
if have aws rds describe-db-instances --db-instance-identifier "$copy"; then
  aws rds delete-db-instance --db-instance-identifier "$copy" --skip-final-snapshot >/dev/null
fi
LEARNER
