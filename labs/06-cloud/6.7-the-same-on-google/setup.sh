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
rm -rf "$HOME_DIR/.google"
install -d -m 700 "$HOME_DIR/.google"
devlab_gcp_api POST "/v1/projects/$project/serviceAccounts/$deployer/keys" '{}' | jq -r .privateKeyData | base64 -d |
  jq --arg url "$DEVLAB_GCP_URL/token" '.token_uri = $url | .auth_uri = $url' >"$HOME_DIR/.google/deployer.json"
jq -e '.private_key and .client_email' "$HOME_DIR/.google/deployer.json" >/dev/null || fail "there is no key for deployer."

# The app's image, under a name that nobody can own on the internet: for Docker, `localhost/...` is a registry in this VM, and there is
# none. So a typing error in the tag brings an error, and not a stranger's image from Docker Hub.
docker tag "$DEVLAB_CLOUD_HELLO_IMAGE" localhost/devlab/hello:1

echo "Writing ~/shop-google and ~/practice..."
word=word-$(devlab_cloud_random 4)
{
  echo "article,price"
  for article in lamp teapot blanket mirror basket; do echo "$article,$((RANDOM % 900 + 100))"; done
} >"$STATE/prices.csv"
echo "$word" >"$STATE/word"
umask 022
# Put together out of the learner's reach, and unpacked by `learner`: the emulator took some seconds to start, and what an open terminal has made
# in the home since then can't send root's files anywhere else.
new=$STATE/home
mkdir -p "$new/practice"
cp -r files/shop-google "$new/shop-google"
cp -r files/tea "$new/practice/tea"
install -m 755 files/ask.sh "$new/practice/ask"
echo "$project" >"$new/practice/project"
sed -i "s/acme-000000/$project/" "$new/shop-google/provider.tf" "$new/practice/tea/provider.tf"
install -m 644 "$STATE/prices.csv" "$new/shop-google/prices.csv"
echo "$word" >"$new/shop-google/VERSION"
chown -R learner:learner "$HOME_DIR/.google"
tar -C "$new" --owner=learner --group=learner -cf - shop-google practice | runuser -u learner -- env -i PATH=/usr/bin:/bin HOME="$HOME_DIR" bash -c \
  'umask 022 && rm -rf ~/shop-google ~/practice && tar -C ~ --no-same-permissions -xf -' || fail "the folders shop-google and practice can't be written."
rm -rf "$new"

echo "Trying OpenTofu, as learner..."
# plan: the tutorial's whole code. A plan makes nothing. As in the check: no login, so nothing in the learner's own ~/.profile can stop it,
# and the output goes into a file: a program that stays in the background would keep a $(...) open.
plan() {
  timeout -k 5 100 runuser -u learner -- env -i HOME="$HOME_DIR" USER=learner LOGNAME=learner LANG=C.UTF-8 PATH=/usr/local/bin:/usr/bin:/bin \
    TF_CLI_CONFIG_FILE="$DEVLAB_TOFU_RC" "${DEVLAB_GCP_SETTINGS[@]}" bash -s <<'LEARNER'
set -euo pipefail
work=$(mktemp -d)
trap 'rm -rf "$work"' EXIT
cp ~/practice/tea/{*.tf,recipe.txt,later/*.tf} "$work"
cd "$work"
tofu init -no-color -input=false </dev/null
tofu plan -no-color -input=false </dev/null
LEARNER
}
number=$(cat files/tea/*.tf files/tea/later/*.tf | grep -c '^resource ')
out=$(mktemp)
trap 'rm -f "$out"' EXIT
if ! plan >"$out" 2>&1 || ! grep -q "^Plan: $number to add, 0 to change, 0 to destroy" "$out"; then
  tail -n 20 "$out" >&2
  fail "OpenTofu can't plan the code of the tutorial."
fi
# Last: the check takes a lab without it as one whose setup didn't finish.
echo "$project" >"$STATE/project"
echo "Lab ready: the project $project is empty, and ~/shop-google waits for your code."
