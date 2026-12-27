#!/usr/bin/env bash
# Lab 6.2 (cloud): an empty account in the emulator with the packet filter on, and two servers in it: `office`, the only one
# that may reach the others over SSH, and `visitor`, somebody else's. The learner is the user `builder`, who may do everything
# with EC2 and nothing else. ~/old-server is what is left of the server that has died: the word it said, and a key and a
# password that don't belong into a new one. All of them are new at every setup. ~/practice is for the tutorial.
# Safe to run more than once.
set -euo pipefail
# shellcheck source=/dev/null
source /opt/devlab/lib/cloud.sh

STATE=/var/lib/devlab/6.2-first-server
HOME_DIR=/home/learner

rm -rf "$STATE" "$HOME_DIR/old-server" "$HOME_DIR/practice"
rm -f "$HOME_DIR"/.ssh/{config,acme,web-key,web-key.pub}
echo "Starting an empty cloud, with its packet filter..."
devlab_cloud_start FLOCI_NETWORK_SECURITY_GROUP_ENFORCEMENT_ENABLED=true

echo "Making the user builder..."
umask 077
mkdir -p "$STATE"
install -d -o learner -g learner -m 700 "$HOME_DIR/.aws" "$HOME_DIR/.ssh"
devlab_cloud_root iam create-user --user-name builder >/dev/null
devlab_cloud_root iam put-user-policy --user-name builder --policy-name servers --policy-document \
  '{"Version":"2012-10-17","Statement":[{"Effect":"Allow","Action":"ec2:*","Resource":"*"}]}'
devlab_cloud_root iam create-access-key --user-name builder --output json |
  jq -r '.AccessKey | "[default]\naws_access_key_id = \(.AccessKeyId)\naws_secret_access_key = \(.SecretAccessKey)"' \
    >"$HOME_DIR/.aws/credentials"

echo "Starting the servers office and visitor..."
# This VM's own address in the network of the servers: for them the learner's laptop.
laptop=$(ip -4 -o addr show to "$DEVLAB_CLOUD_SUBNET" | awk '{ sub("/.*", "", $4); print $4; exit }')
[[ $laptop =~ ^[0-9.]+$ ]] || { echo "This VM has no address in the servers' network." >&2; exit 1; }
ssh-keygen -q -t ed25519 -N '' -C acme -f "$STATE/acme" </dev/null
DEVLAB_CLOUD_FILES=yes devlab_cloud_root ec2 import-key-pair --key-name acme \
  --public-key-material "fileb://$STATE/acme.pub" >/dev/null
for name in office visitor; do
  group=$(devlab_cloud_group "$name" 22 --cidr "$laptop/32")
  devlab_cloud_machine "$group" --key-name acme \
    --tag-specifications "ResourceType=instance,Tags=[{Key=Name,Value=$name}]" >"$STATE/$name"
  echo "$group" >"$STATE/$name-group"
done

config="# Made by the lab. The servers of this lab are made new all the time and get used addresses again, so their host keys
# aren't compared here. At work, never switch that off.
# The addresses of office and visitor can change when this VM restarts, so each connection asks AWS for them.
Host office visitor 10.250.60.*
  User root
  StrictHostKeyChecking no
  UserKnownHostsFile /dev/null
  LogLevel ERROR
  ConnectTimeout 5"
for name in office visitor; do
  id=$(cat "$STATE/$name")
  devlab_cloud_until 60 devlab_cloud_address "$id" || { echo "The server $name didn't start." >&2; exit 1; }
  address=$(devlab_cloud_address "$id")
  config="$config
Host $name
  IdentityFile ~/.ssh/acme
  ProxyCommand nc \$(aws --endpoint-url http://localhost:4566 --region us-east-1 ec2 describe-instances --instance-ids $id --query 'Reservations[0].Instances[0].PublicIpAddress' --output text) 22"
  devlab_cloud_until 60 ssh -n -F /dev/null -i "$STATE/acme" -o BatchMode=yes -o StrictHostKeyChecking=no \
    -o UserKnownHostsFile=/dev/null -o ConnectTimeout=3 "root@$address" true ||
    { echo "The server $name doesn't let anybody in over SSH." >&2; exit 1; }
done
echo "$config" >"$HOME_DIR/.ssh/config"
cp "$STATE/acme" "$HOME_DIR/.ssh/acme"

echo "Putting the old server's notes into place..."
# AWS's key IDs have capital letters and the digits 2 to 7. These two were never real.
key="AKIA$(devlab_cloud_random 10 | tr 'a-f0189' 'A-FQRST')"
key=${key:0:20}
secret=$(devlab_cloud_random 20)
password=$(devlab_cloud_random 9)
word=$(devlab_cloud_random 4)
echo "word-$word" >"$STATE/word"
printf '%s\n' "$key" "$secret" "$password" >"$STATE/secrets"
mkdir -p "$HOME_DIR/old-server"
cat >"$HOME_DIR/old-server/start.sh" <<FILE
#!/bin/bash
# Timur, 2 years ago: after every crash, log in and type all this again!!
export AWS_ACCESS_KEY_ID=$key         # only for copying the logs away
export AWS_SECRET_ACCESS_KEY=$secret
export DB_PASSWORD=$password               # from the time when it had a database
export PORT=8080
export APP_VERSION=word-$word
/opt/go-hello &
FILE

umask 022
install -d -m 755 "$HOME_DIR/practice"
install -m 644 files/* "$HOME_DIR/practice/"
chown -R learner:learner "$HOME_DIR"/{.aws,old-server,practice} "$HOME_DIR"/.ssh/{config,acme}
echo "Lab ready: the old server is gone, and only its notes are left."
