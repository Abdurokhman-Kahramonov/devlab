#!/usr/bin/env bash
# Lab 6.1: solves the lab as `learner` would, without questions. Safe to run more than once.
set -euo pipefail
cd /
runuser -l learner -c 'bash -s' <<'LEARNER'
set -euo pipefail
export AWS_ENDPOINT_URL=http://localhost:4566 AWS_REGION=us-east-1 AWS_PAGER="" AWS_PROFILE=root
account=arn:aws:iam::000000000000
work=$(mktemp -d)
trap 'rm -rf "$work"' EXIT
have() { "$@" >/dev/null 2>&1; }

cat >"$work/read.json" <<'JSON'
{"Version": "2012-10-17", "Statement": [
  {"Effect": "Allow", "Action": "s3:ListBucket", "Resource": "arn:aws:s3:::reports"},
  {"Effect": "Allow", "Action": "s3:GetObject", "Resource": "arn:aws:s3:::reports/*"}]}
JSON
have aws iam get-group --group-name readers || aws iam create-group --group-name readers >/dev/null
aws iam put-group-policy --group-name readers --policy-name read-reports --policy-document "file://$work/read.json"
have aws iam get-user --user-name reader || aws iam create-user --user-name reader >/dev/null
aws iam add-user-to-group --group-name readers --user-name reader
if ! have aws --profile reader sts get-caller-identity; then
  aws iam create-access-key --user-name reader --output json |
    jq -r '.AccessKey | "\n[reader]\naws_access_key_id = \(.AccessKeyId)\naws_secret_access_key = \(.SecretAccessKey)"' >>~/.aws/credentials
fi

device=$account:mfa/reader
if [ ! -s ~/.aws/mfa-seed ]; then
  aws iam create-virtual-mfa-device --virtual-mfa-device-name reader --outfile ~/.aws/mfa-seed \
    --bootstrap-method Base32StringSeed >/dev/null
  chmod 600 ~/.aws/mfa-seed
  aws iam enable-mfa-device --user-name reader --serial-number "$device" \
    --authentication-code1 "$(oathtool --totp -b -N '30 seconds ago' @"$HOME/.aws/mfa-seed")" \
    --authentication-code2 "$(oathtool --totp -b @"$HOME/.aws/mfa-seed")"
fi

cat >"$work/trust.json" <<JSON
{"Version": "2012-10-17", "Statement": [
  {"Effect": "Allow", "Principal": {"AWS": "$account:user/reader"}, "Action": "sts:AssumeRole",
   "Condition": {"Bool": {"aws:MultiFactorAuthPresent": "true"}}}]}
JSON
cat >"$work/release.json" <<'JSON'
{"Version": "2012-10-17", "Statement": [
  {"Effect": "Allow", "Action": "s3:PutObject", "Resource": "arn:aws:s3:::releases/shop/*"}]}
JSON
have aws iam get-role --role-name deployer ||
  aws iam create-role --role-name deployer --assume-role-policy-document "file://$work/trust.json" >/dev/null
aws iam update-assume-role-policy --role-name deployer --policy-document "file://$work/trust.json"
aws iam put-role-policy --role-name deployer --policy-name release --policy-document "file://$work/release.json"
aws configure set role_arn "$account:role/deployer" --profile deployer
aws configure set source_profile reader --profile deployer
aws configure set mfa_serial "$device" --profile deployer

if have aws iam get-user --user-name ci-old; then
  for key in $(aws iam list-access-keys --user-name ci-old --query 'AccessKeyMetadata[].AccessKeyId' --output text); do
    aws iam delete-access-key --user-name ci-old --access-key-id "$key"
  done
  aws iam detach-user-policy --user-name ci-old --policy-arn arn:aws:iam::aws:policy/AdministratorAccess 2>/dev/null || true
fi
LEARNER
