#!/usr/bin/env bash
# Lab 6.5 (cloud): an empty account in the emulator, and in it the user `builder`, who may do everything with networks, servers and
# load balancers. ~/shop-window has the beginning of the code and the user data; the learner writes the rest. ~/practice/tea is for the
# tutorial. In the cloud itself there is nothing yet.
# The packet filter is off: Floci's covers machines but no load balancer, so the rules of the groups are read and not tried (D86).
# At the end `learner` plans the tutorial's whole code, in a folder that goes away again: that proves the keys, the rights for looking,
# and that OpenTofu and its provider work without the internet.
# Safe to run more than once.
set -euo pipefail
# shellcheck source=/dev/null
source /opt/devlab/lib/cloud.sh

HOME_DIR=/home/learner

fail() { echo "This lab didn't come up as it should: $1" >&2; exit 1; }

# As in 6.1 to 6.4: everything that is written into the learner's home below is deleted first (~/.aws by devlab_cloud_start). `rm`
# takes a link away and not what it leads to.
rm -rf "$HOME_DIR/shop-window" "$HOME_DIR/practice"
echo "Starting an empty cloud..."
devlab_cloud_start

# What the learner gets is put together out of his reach, and unpacked by `learner` below: the emulator took some seconds to start, and what an
# open terminal has made in the home since then can't send root's files anywhere else.
new=$(mktemp -d)
out=$(mktemp)
trap 'rm -rf "$new" "$out"' EXIT

echo "Making the user builder..."
umask 077
mkdir "$new/.aws"
devlab_cloud_root iam create-user --user-name builder >/dev/null
devlab_cloud_root iam put-user-policy --user-name builder --policy-name builder --policy-document \
  '{"Version":"2012-10-17","Statement":[{"Effect":"Allow","Action":["ec2:*","elasticloadbalancing:*","autoscaling:*"],"Resource":"*"}]}'
devlab_cloud_root iam create-access-key --user-name builder --output json |
  jq -r '.AccessKey | "[default]\naws_access_key_id = \(.AccessKeyId)\naws_secret_access_key = \(.SecretAccessKey)"' \
    >"$new/.aws/credentials"

echo "Writing ~/shop-window and ~/practice..."
umask 022
mkdir "$new/practice"
cp -r files/shop-window "$new/shop-window"
cp -r files/tea "$new/practice/tea"
tar -C "$new" --owner=learner --group=learner -cf - .aws shop-window practice |
  timeout -k 5 30 runuser -u learner -- env -i PATH=/usr/bin:/bin HOME="$HOME_DIR" bash -c \
    'umask 022 && rm -rf ~/.aws ~/shop-window ~/practice && tar -C ~ --no-same-permissions -xf -' ||
  fail "the folders .aws, shop-window and practice can't be written."

echo "Trying OpenTofu, as learner..."
# plan: the tutorial's whole code. A plan makes nothing. As in the check: no login, so nothing in the learner's own ~/.profile can stop it,
# and the output goes into a file: a program that stays in the background would keep a $(...) open.
plan() {
  timeout -k 5 120 runuser -u learner -- env -i HOME="$HOME_DIR" USER=learner LOGNAME=learner LANG=C.UTF-8 PATH=/usr/local/bin:/usr/bin:/bin \
    TF_CLI_CONFIG_FILE="$DEVLAB_TOFU_RC" AWS_ENDPOINT_URL="$DEVLAB_CLOUD_URL" AWS_EC2_METADATA_DISABLED=true bash -s <<'LEARNER'
set -euo pipefail
work=$(mktemp -d)
trap 'rm -rf "$work"' EXIT
cp ~/practice/tea/{main.tf,tea.sh,later/*.tf} "$work"
cd "$work"
tofu init -no-color -input=false </dev/null
tofu plan -no-color -input=false </dev/null
LEARNER
}
number=$(cat files/tea/main.tf files/tea/later/*.tf | grep -c '^resource ')
if ! plan >"$out" 2>&1 || ! grep -q "^Plan: $number to add, 0 to change, 0 to destroy" "$out"; then
  tail -n 20 "$out" >&2
  fail "OpenTofu can't plan the code of the tutorial."
fi
echo "Lab ready: the cloud is empty, and ~/shop-window waits for your code."
