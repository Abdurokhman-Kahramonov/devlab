#!/usr/bin/env bash
# Lab 6.8 (cloud), a boss lab: the shop window of 6.5 in the emulator, built from code and tested working first (devlab_cloud_with_network),
# and only then broken, as on an evening on which two people are in a hurry. The faults:
#   1. start.sh gets the settings from their new place, but a typing error stops it before the app starts. Every server is new since then.
#   2. The target group sends to port 8000, and the app listens on 8080.
#   3. The role may still read only the old place of the settings.
#   4. SSH is open for the whole world. That was done by hand, so only `tofu plan` knows it.
#   5. The key that did it, of the user `helper`, is in the team's chat and still works.
# The learner is the user `builder`. The text of the page and all keys are new at every setup. ~/practice/tea is for the tutorial.
# The packet filter is off: Floci's covers machines but no load balancer, so the rules of the groups are read and not tried (D86).
# What the story says is proved at the end.
# Safe to run more than once.
set -euo pipefail
# shellcheck source=/dev/null
source /opt/devlab/lib/cloud.sh

STATE=/var/lib/devlab/6.8-shop-window-down
HOME_DIR=/home/learner
OLD=shop-window/settings.env
NEW=shop-window/2027/settings.env

fail() { echo "This lab didn't come up as it should: $1" >&2; exit 1; }

# As in 6.1 to 6.5: everything that is written into the learner's home below is deleted first. `rm` takes a link away and not what it leads
# to. What comes minutes later is written by `learner` himself, or with `install`, which replaces a link: a new one could be there by then.
rm -rf "$STATE" "$HOME_DIR/shop-window" "$HOME_DIR/practice" "$HOME_DIR/evening.txt" "$HOME_DIR/postmortem.md"
echo "Starting an empty cloud..."
devlab_cloud_start

echo "Building the shop window from its code (this takes a minute or two)..."
umask 077
mkdir -p "$STATE"
text=winter-sale-$(devlab_cloud_random 4)
devlab_cloud_with_network "$text" || fail "the shop window doesn't work, and it has to before it can break."

echo "Filling the rest of the bucket..."
devlab_cloud_root s3 cp --quiet - s3://acme-settings/tea-room/2027/settings.env <<<"TEXT=tea-of-the-day-$(devlab_cloud_random 4)"
devlab_cloud_root s3 cp --quiet - s3://acme-settings/shop/db.env <<<"DB_PASSWORD=$(devlab_cloud_random 12)"

echo "An evening passes..."
# The user `helper`: his key has the right for the servers and the network.
devlab_cloud_root iam create-user --user-name helper >/dev/null
devlab_cloud_root iam put-user-policy --user-name helper --policy-name helper --policy-document \
  '{"Version":"2012-10-17","Statement":[{"Effect":"Allow","Action":"ec2:*","Resource":"*"}]}'
devlab_cloud_root iam create-access-key --user-name helper \
  --query 'AccessKey.[AccessKeyId,SecretAccessKey]' --output text >"$STATE/helper-key"
read -r key_id secret <"$STATE/helper-key"
[ -n "$secret" ] || fail "the user helper has no key."

# The settings get their new place, and the old file goes.
devlab_cloud_root s3 mv --quiet "s3://acme-settings/$OLD" "s3://acme-settings/$NEW"
settings=$(devlab_cloud_root s3 cp --quiet "s3://acme-settings/$NEW" -)
grep -qx "TEXT=$text" <<<"$settings" || fail "the settings aren't what they should be."

# The code, changed and applied by `learner`, because the files and the state are his.
runuser -u learner -- env -i PATH=/usr/bin:/bin HOME="$HOME_DIR" bash -s <<'LEARNER' || fail "the code didn't break as it should."
set -euo pipefail
cd ~/shop-window
sed -i 's#/shop-window/settings.env$#/shop-window/2027/settings.env#; s#^chmod 755 /usr/local/bin/shop-window$#chmod 755 /usr/local/bin/shop-widnow#' start.sh
sed -i 's/^  port                 = 8080$/  port                 = 8000/' servers.tf
grep -q '^SETTINGS=acme-settings/shop-window/2027/settings.env$' start.sh
grep -q '^chmod 755 /usr/local/bin/shop-widnow$' start.sh
grep -q '^  port                 = 8000$' servers.tf
LEARNER
devlab_cloud_window_tofu apply -no-color -input=false -auto-approve >/dev/null || fail "OpenTofu can't apply the evening's change."
# The copy of the state from before would be an answer sheet.
runuser -u learner -- rm -f "$HOME_DIR/shop-window/terraform.tfstate.backup"

# SSH for everybody, by hand, with the key of `helper`.
group=$(devlab_cloud_root ec2 describe-security-groups --filters Name=group-name,Values=web --query 'SecurityGroups[0].GroupId' --output text)
[[ $group =~ ^sg-[0-9a-f]+$ ]] || fail "the servers have no security group."
devlab_cloud_aws "$key_id" "$secret" "" ec2 authorize-security-group-ingress --group-id "$group" --ip-permissions \
  '[{"IpProtocol":"tcp","FromPort":22,"ToPort":22,"IpRanges":[{"CidrIp":"0.0.0.0/0","Description":"Timur, only for tonight"}]}]' >/dev/null

echo "Writing ~/evening.txt and ~/practice..."
chat=$(cat files/evening.txt)
chat=${chat//@KEY_ID@/"$key_id"}
printf '%s\n' "${chat//@SECRET@/"$secret"}" >"$STATE/evening.txt"
# -T: also a link to a folder is replaced, and not followed.
install -T -o learner -g learner -m 600 "$STATE/evening.txt" "$HOME_DIR/evening.txt"
rm -f "$STATE/evening.txt"
tar -C files -cf - tea | runuser -u learner -- env -i PATH=/usr/bin:/bin HOME="$HOME_DIR" bash -c \
  'umask 022 && rm -rf ~/practice && mkdir ~/practice && tar -C ~/practice --no-same-permissions -xf -' || fail "the folder practice can't be written."

echo "Looking whether everything is as bad as the story says..."
# broken: the group has two servers, on both the user data stopped at the typing error, and no visitor gets the page.
broken() {
  local list id name
  list=$(devlab_cloud_names_of autoscaling describe-auto-scaling-groups --auto-scaling-group-names shop-window \
    --query 'AutoScalingGroups[0].Instances[].InstanceId')
  [ "$(grep -c . <<<"$list")" = 2 ] || return 1
  for id in $list; do
    devlab_cloud_from "$id" 'grep -q "shop-widnow.*No such file" /var/log/cloud-init-output.log' 5 || return 1
  done
  name=$(devlab_cloud_root elbv2 describe-load-balancers --names front --query 'LoadBalancers[0].DNSName' --output text) || return 1
  [[ $(devlab_cloud_http --resolve "$name:80:127.0.0.1" "http://$name/") == 5* ]]
}
devlab_cloud_until 120 broken || fail "the shop window isn't down as it should be."
rc=0
plan=$(devlab_cloud_window_tofu plan -no-color -input=false -detailed-exitcode 2>&1) || rc=$?
if [ "$rc" != 2 ] || ! grep -q '# aws_security_group.web will be updated in-place' <<<"$plan" ||
  ! grep -q '^Plan: 0 to add, 1 to change, 0 to destroy' <<<"$plan"; then
  tail -n 20 <<<"$plan" >&2
  fail "the plan doesn't show the rule that was made by hand, and only that."
fi
devlab_cloud_aws "$key_id" "$secret" "" sts get-caller-identity >/dev/null 2>&1 || fail "the key of helper doesn't work."
# Last: the check takes a lab without it as one whose setup didn't finish.
echo "$text" >"$STATE/text"
echo "Lab ready: Acme's shop window is down, and it is your turn."
