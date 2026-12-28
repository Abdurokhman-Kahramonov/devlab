#!/usr/bin/env bash
# Lab 6.7 (cloud): an empty Google Cloud in the emulator (floci-gcp), with one project whose name is new at every setup. In it are the
# account `deployer`, for OpenTofu, and a bucket `...-salaries` of somebody else, which nobody new may read. ~/shop-google has the beginning
# of the code, the price list and the word for the app; the learner writes the rest. ~/practice is for the tutorial. AWS isn't running here.
# At the end `learner` plans the tutorial's whole code, in a folder that goes away again: that proves the key and that OpenTofu works
# without the internet.
# Safe to run more than once.
set -euo pipefail
# shellcheck source=/dev/null
source /opt/devlab/lib/cloud.sh

STATE=/var/lib/devlab/6.7-the-same-on-google
HOME_DIR=/home/learner

fail() { echo "This lab didn't come up as it should: $1" >&2; exit 1; }

# As in 6.1 to 6.5: everything that is written into the learner's home below is deleted first. `rm` takes a link away and not what it
# leads to, so root writes only into new files.
rm -rf "$STATE" "$HOME_DIR/shop-google" "$HOME_DIR/practice" "$HOME_DIR/.google"

echo "Starting an empty Google Cloud..."
project=acme-$(devlab_cloud_random 3)
devlab_cloud_repair
devlab_cloud_reset
devlab_cloud_environment
devlab_gcp_start "$project"

echo "Making the project $project..."
umask 077
mkdir -p "$STATE"
deployer=deployer@$project.iam.gserviceaccount.com
# shellcheck disable=SC2034 # devlab_gcp_api reads it
DEVLAB_GCP_TOKEN=$(devlab_gcp_token "$project" deployer)
# The emulator's `owner` may do nothing in buckets. It gives deployer a rule on each new bucket instead, and that is gone as soon as somebody
# replaces the bucket's rules (google_storage_bucket_iam_policy). With this role in the project deployer can't lock itself out. On the real
# Google Cloud an owner has these rights anyway.
devlab_gcp_api POST "/v1/projects/$project:setIamPolicy" "{\"policy\":{\"bindings\":[
  {\"role\":\"roles/owner\",\"members\":[\"serviceAccount:$deployer\"]},
  {\"role\":\"roles/storage.admin\",\"members\":[\"serviceAccount:$deployer\"]}]}}" >/dev/null
devlab_gcp_api POST "/storage/v1/b?project=$project" \
  "{\"name\":\"$project-salaries\",\"location\":\"EU\",\"iamConfiguration\":{\"uniformBucketLevelAccess\":{\"enabled\":true}}}" >/dev/null
devlab_gcp_api POST "/upload/storage/v1/b/$project-salaries/o?uploadType=media&name=salaries.csv" \
  "Nodira,$((RANDOM % 900 + 1000))" >/dev/null

# deployer's key. It asks for its tokens in this VM, and not at Google.
install -d -m 700 "$HOME_DIR/.google"
devlab_gcp_api POST "/v1/projects/$project/serviceAccounts/$deployer/keys" '{}' | jq -r .privateKeyData | base64 -d |
  jq --arg url "$DEVLAB_GCP_URL/token" '.token_uri = $url | .auth_uri = $url' >"$HOME_DIR/.google/deployer.json"
jq -e '.private_key and .client_email' "$HOME_DIR/.google/deployer.json" >/dev/null || fail "there is no key for deployer."

# When this VM starts again, Docker brings the emulator back, but not the containers that it has made for Cloud Run. The emulator goes on
# using such a container when it runs again before somebody asks for it.
cat >/usr/local/sbin/devlab-gcp-back <<'SH'
#!/bin/sh
# devlab (lab 6.7): the containers of Cloud Run that ended together with this VM or with Docker.
docker ps -aq --filter 'name=^/?floci-gcp-cloudrun-' --filter status=exited | xargs -r docker start
SH
chmod 755 /usr/local/sbin/devlab-gcp-back
cat >/etc/systemd/system/devlab-gcp-back.service <<'UNIT'
[Unit]
Description=devlab: the containers of Cloud Run come back with Docker
Requires=docker.service
After=docker.service

[Service]
Type=oneshot
RemainAfterExit=yes
ExecStart=/usr/local/sbin/devlab-gcp-back
TimeoutStartSec=60

[Install]
WantedBy=docker.service
UNIT
chmod 644 /etc/systemd/system/devlab-gcp-back.service
systemctl daemon-reload
systemctl enable --quiet devlab-gcp-back.service
systemctl start devlab-gcp-back.service

echo "Writing ~/shop-google and ~/practice..."
word=word-$(devlab_cloud_random 4)
{
  echo "article,price"
  for article in lamp teapot blanket mirror basket; do echo "$article,$((RANDOM % 900 + 100))"; done
} >"$STATE/prices.csv"
echo "$word" >"$STATE/word"
umask 022
cp -r files/shop-google "$HOME_DIR/shop-google"
mkdir -p "$HOME_DIR/practice"
cp -r files/tea "$HOME_DIR/practice/tea"
install -m 755 files/ask.sh "$HOME_DIR/practice/ask"
echo "$project" >"$HOME_DIR/practice/project"
sed -i "s/acme-000000/$project/" "$HOME_DIR/shop-google/provider.tf" "$HOME_DIR/practice/tea/provider.tf"
install -m 644 "$STATE/prices.csv" "$HOME_DIR/shop-google/prices.csv"
echo "$word" >"$HOME_DIR/shop-google/VERSION"
chown -R learner:learner "$HOME_DIR"/{.google,shop-google,practice}

echo "Trying OpenTofu, as learner..."
# plan: the tutorial's whole code. A plan makes nothing.
plan() {
  runuser -l learner -c 'bash -s' <<'LEARNER'
set -euo pipefail
export GOOGLE_STORAGE_CUSTOM_ENDPOINT=http://localhost:4588/storage/v1/ GOOGLE_IAM_BETA_CUSTOM_ENDPOINT=http://localhost:4588/v1/
export GOOGLE_COMPUTE_CUSTOM_ENDPOINT=http://localhost:4588/compute/v1/ GOOGLE_CLOUD_RUN_V2_CUSTOM_ENDPOINT=http://localhost:4588/v2/
export TF_CLI_CONFIG_FILE=/etc/tofu.rc
work=$(mktemp -d)
trap 'rm -rf "$work"' EXIT
cp ~/practice/tea/{*.tf,recipe.txt,later/*.tf} "$work"
cd "$work"
timeout -k 5 60 tofu init -no-color -input=false </dev/null
timeout -k 5 60 tofu plan -no-color -input=false </dev/null
LEARNER
}
number=$(cat files/tea/*.tf files/tea/later/*.tf | grep -c '^resource ')
if ! out=$(plan 2>&1) || ! grep -q "^Plan: $number to add, 0 to change, 0 to destroy" <<<"$out"; then
  tail -n 20 <<<"$out" >&2
  fail "OpenTofu can't plan the code of the tutorial."
fi
# Last: the check takes a lab without it as one whose setup didn't finish.
echo "$project" >"$STATE/project"
echo "Lab ready: the project $project is empty, and ~/shop-google waits for your code."
