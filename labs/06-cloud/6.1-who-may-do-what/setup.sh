#!/usr/bin/env bash
# Lab 6.1 (cloud): an empty account in the emulator, with three buckets and the old user `ci-old`: all rights, and two
# active keys. One of them is "leaked". The only key the learner has is the account's root. All keys but the
# root's are new at every setup. ~/practice is for the tutorial. Safe to run more than once.
set -euo pipefail
# shellcheck source=/dev/null
source /opt/devlab/lib/cloud.sh

STATE=/var/lib/devlab/6.1-who-may-do-what
HOME_DIR=/home/learner

rm -rf "$STATE" "$HOME_DIR/leak" "$HOME_DIR/practice"
echo "Starting an empty cloud..."
devlab_cloud_start

echo "Filling Acme's account..."
work=$(mktemp -d)
trap 'rm -rf "${work:?}"' EXIT
for bucket in reports salaries releases; do
  devlab_cloud_root s3api create-bucket --bucket "$bucket" >/dev/null
done
printf 'product,sold\ntea,%s\ncoffee,%s\n' "$((RANDOM % 900 + 100))" "$((RANDOM % 900 + 100))" >"$work/2026-10.csv"
printf 'product,sold\ntea,%s\ncoffee,%s\n' "$((RANDOM % 900 + 100))" "$((RANDOM % 900 + 100))" >"$work/2026-11.csv"
printf 'name,salary\nNodira,%s\nTimur,%s\n' "$((RANDOM % 900 + 1000))" "$((RANDOM % 900 + 1000))" >"$work/2026.csv"
echo "shop 1.0" >"$work/notes.txt"
devlab_cloud_root s3 cp --quiet "$work/2026-10.csv" s3://reports/monthly/2026-10.csv
devlab_cloud_root s3 cp --quiet "$work/2026-11.csv" s3://reports/monthly/2026-11.csv
devlab_cloud_root s3 cp --quiet "$work/2026.csv" s3://salaries/2026.csv
devlab_cloud_root s3 cp --quiet "$work/notes.txt" s3://releases/shop/1.0/notes.txt

devlab_cloud_root iam create-user --user-name ci-old >/dev/null
devlab_cloud_root iam attach-user-policy --user-name ci-old \
  --policy-arn arn:aws:iam::aws:policy/AdministratorAccess
new_key() {
  devlab_cloud_root iam create-access-key --user-name ci-old \
    --query 'AccessKey.[AccessKeyId,SecretAccessKey]' --output text
}
(
  umask 077
  mkdir -p "$STATE"
  new_key >"$STATE/leaked"
)
new_key >/dev/null # the second one, which nobody remembers
read -r id secret <"$STATE/leaked"

install -d -o learner -g learner -m 700 "$HOME_DIR/.aws" "$HOME_DIR/leak"
printf '[root]\naws_access_key_id = test\naws_secret_access_key = test\n' >"$HOME_DIR/.aws/credentials"
printf '# found in a public repository: old-build-server/deploy.env\nAWS_ACCESS_KEY_ID=%s\nAWS_SECRET_ACCESS_KEY=%s\n' \
  "$id" "$secret" >"$HOME_DIR/leak/found-in-public.env"
chown learner:learner "$HOME_DIR/.aws/credentials" "$HOME_DIR/leak/found-in-public.env"
chmod 600 "$HOME_DIR/.aws/credentials" "$HOME_DIR/leak/found-in-public.env"

install -d -o learner -g learner -m 755 "$HOME_DIR/practice"
install -o learner -g learner -m 644 files/*.json "$HOME_DIR/practice/"
echo "Lab ready: everybody at Acme uses the root key."
