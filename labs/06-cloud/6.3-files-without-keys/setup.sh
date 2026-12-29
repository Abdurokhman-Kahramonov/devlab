#!/usr/bin/env bash
# Lab 6.3 (cloud): an empty account in the emulator with the packet filter on (D86), and in it Acme's price lists: a bucket that
# everybody in the world can read, with its versions switched off after the upload and then one file deleted, so its old version is
# still there behind a delete marker; and the launch template `price-page`, whose user data has a key that may read the whole
# bucket. The learner is the user `builder`. All keys, prices and numbers are new at every setup. ~/practice is for the tutorial.
# What the story says is proved at the end: a stranger gets a contract, and a server from the template shows the prices.
# Safe to run more than once.
set -euo pipefail
# shellcheck source=/dev/null
source /opt/devlab/lib/cloud.sh

STATE=/var/lib/devlab/6.3-files-without-keys
HOME_DIR=/home/learner
BUCKET=acme-price-lists
URL=$DEVLAB_CLOUD_URL/$BUCKET

fail() { echo "This lab didn't come up as it should: $1" >&2; exit 1; }

# As in 6.1 and 6.2: everything that is written into the learner's home below is deleted first (~/.aws by devlab_cloud_start). `rm`
# takes a link away and not what it leads to, so root writes only into new files.
rm -rf "$STATE" "$HOME_DIR/price-page" "$HOME_DIR/practice" "$HOME_DIR/link.txt"
rm -f "$HOME_DIR"/.ssh/{config,acme}
echo "Starting an empty cloud, with its packet filter..."
devlab_cloud_start FLOCI_NETWORK_SECURITY_GROUP_ENFORCEMENT_ENABLED=true

echo "Making the user builder..."
umask 077
mkdir -p "$STATE/originals/prices" "$STATE/originals/contracts"
install -d -o learner -g learner -m 700 "$HOME_DIR/.aws" "$HOME_DIR/.ssh"
devlab_cloud_root iam create-user --user-name builder >/dev/null
devlab_cloud_root iam put-user-policy --user-name builder --policy-name builder --policy-document \
  '{"Version":"2012-10-17","Statement":[{"Effect":"Allow","Action":["s3:*","ec2:*","iam:*"],"Resource":"*"}]}'
devlab_cloud_root iam create-access-key --user-name builder --output json |
  jq -r '.AccessKey | "[default]\naws_access_key_id = \(.AccessKeyId)\naws_secret_access_key = \(.SecretAccessKey)"' \
    >"$HOME_DIR/.aws/credentials"

echo "Filling the bucket $BUCKET, and leaving it open..."
cd "$STATE/originals"
for month in 2026-10 2026-11 2026-12; do
  printf '# Acme price list %s, number %s\nproduct,price\ntea,%s\ncoffee,%s\nsugar,%s\n' "$month" "$(devlab_cloud_random 4)" \
    "$((RANDOM % 40 + 20))" "$((RANDOM % 40 + 60))" "$((RANDOM % 9 + 10))" >"prices/$month.csv"
done
for supplier in Karim Salima; do
  # Karim gets more: that is how the story begins.
  price=$((RANDOM % 40 + 100))
  [ "$supplier" = Salima ] || price=$((price + 50))
  printf 'Contract 2027 between Acme and %s, number %s\nAcme pays %s for a sack of tea.\nThis price is a secret.\n' "$supplier" \
    "$(devlab_cloud_random 4)" "$price" >"contracts/${supplier,,}-2027.txt"
done
devlab_cloud_root s3api create-bucket --bucket "$BUCKET" >/dev/null
# A new bucket is closed, here as on AWS. Somebody has switched that off, and then let in everybody.
devlab_cloud_root s3api delete-public-access-block --bucket "$BUCKET"
devlab_cloud_root s3api put-bucket-policy --bucket "$BUCKET" --policy "$(jq -n --arg bucket "arn:aws:s3:::$BUCKET" '
  {Version: "2012-10-17", Statement: [{Sid: "QuickFixForTheWebsite", Effect: "Allow", Principal: "*",
    Action: ["s3:GetObject", "s3:ListBucket"], Resource: [$bucket, $bucket + "/*"]}]}')"
devlab_cloud_root s3api put-bucket-versioning --bucket "$BUCKET" --versioning-configuration Status=Enabled
for file in prices/* contracts/*; do devlab_cloud_root s3 cp --quiet "$file" "s3://$BUCKET/$file"; done
devlab_cloud_root s3api put-bucket-versioning --bucket "$BUCKET" --versioning-configuration Status=Suspended
devlab_cloud_root s3api delete-object --bucket "$BUCKET" --key prices/2026-11.csv >/dev/null
cd - >/dev/null

echo "Making the template of the price page..."
devlab_cloud_root iam create-user --user-name price-page >/dev/null
devlab_cloud_root iam put-user-policy --user-name price-page --policy-name read --policy-document "$(jq -n \
  --arg bucket "arn:aws:s3:::$BUCKET" '{Version: "2012-10-17", Statement: [{Effect: "Allow",
    Action: ["s3:GetObject", "s3:ListBucket"], Resource: [$bucket, $bucket + "/*"]}]}')"
devlab_cloud_root iam create-access-key --user-name price-page \
  --query 'AccessKey.[AccessKeyId,SecretAccessKey]' --output text >"$STATE/old-key"
read -r key_id secret <"$STATE/old-key"
script=$(cat files/price-page.sh)
script=${script//@KEY_ID@/"$key_id"}
printf '%s\n' "${script//@SECRET@/"$secret"}" >"$STATE/start.sh"

# This VM's own address in the network of the servers: for them the learner's laptop.
laptop=$(ip -4 -o addr show to "$DEVLAB_CLOUD_SUBNET" | awk '{ sub("/.*", "", $4); print $4; exit }')
[[ $laptop =~ ^[0-9.]+$ ]] || fail "this VM has no address in the servers' network."
group=$(devlab_cloud_group price-page 22 --cidr "$laptop/32" 8080 --cidr 0.0.0.0/0)
ssh-keygen -q -t ed25519 -N '' -C acme -f "$STATE/acme" </dev/null
DEVLAB_CLOUD_FILES=yes devlab_cloud_root ec2 import-key-pair --key-name acme \
  --public-key-material "fileb://$STATE/acme.pub" >/dev/null
# In a file, not on the command line: the key is in it.
jq -n --arg group "$group" --arg image "$DEVLAB_CLOUD_AMI" --rawfile script "$STATE/start.sh" \
  '{ImageId: $image, InstanceType: "t3.micro", KeyName: "acme", SecurityGroupIds: [$group], UserData: ($script | @base64)}' \
  >"$STATE/template.json"
DEVLAB_CLOUD_FILES=yes devlab_cloud_root ec2 create-launch-template --launch-template-name price-page \
  --launch-template-data "file://$STATE/template.json" >/dev/null
rm -f "$STATE/template.json"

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
mkdir -p "$HOME_DIR/price-page"
cp "$STATE/start.sh" "$HOME_DIR/price-page/start.sh"

echo "Looking whether everything is as bad as the story says..."
for path in "" /contracts/karim-2027.txt /prices/2026-12.csv; do
  [ "$(devlab_cloud_http "$URL$path")" = 200 ] || fail "a stranger can't get $BUCKET$path."
done
devlab_cloud_root s3api list-object-versions --bucket "$BUCKET" --prefix prices/2026-11.csv --output json |
  jq -e '(.Versions | length) == 1 and .Versions[0].VersionId != "null" and .DeleteMarkers[0].IsLatest' >/dev/null ||
  fail "the deleted file has no old version."
number=$(sed -n '1s/.*number //p' "$STATE/originals/prices/2026-12.csv")
page_shows() { [[ $(devlab_cloud_from "$1" 'curl -s -m 5 http://localhost:8080/' 10) == *"number $number"* ]]; }
server=$(devlab_cloud_root ec2 run-instances --launch-template LaunchTemplateName=price-page \
  --query 'Instances[0].InstanceId' --output text)
devlab_cloud_until 60 page_shows "$server" || fail "a server from the template doesn't show the price list."
devlab_cloud_root ec2 terminate-instances --instance-ids "$server" >/dev/null

umask 022
install -d -m 755 "$HOME_DIR/practice"
install -m 644 files/tea-*.json "$HOME_DIR/practice/"
chown -R learner:learner "$HOME_DIR"/{.aws,price-page,practice} "$HOME_DIR"/.ssh/{config,acme}
echo "Lab ready: the whole world can read Acme's price lists, and its contracts."
