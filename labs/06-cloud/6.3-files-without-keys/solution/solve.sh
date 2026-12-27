#!/usr/bin/env bash
# Lab 6.3: solves the lab as `learner` would, without questions. Safe to run more than once.
set -euo pipefail
cd /
runuser -l learner -c 'bash -s' <<'LEARNER'
set -euo pipefail
export AWS_ENDPOINT_URL=http://localhost:4566 AWS_REGION=us-east-1 AWS_PAGER=""
work=$(mktemp -d)
trap 'rm -rf "$work"' EXIT
have() { "$@" >/dev/null 2>&1; }
bucket=acme-price-lists
lost=prices/2026-11.csv

# The bucket: closed, and versions on again.
aws s3api put-public-access-block --bucket "$bucket" --public-access-block-configuration \
  BlockPublicAcls=true,IgnorePublicAcls=true,BlockPublicPolicy=true,RestrictPublicBuckets=true
aws s3api delete-bucket-policy --bucket "$bucket"
aws s3api put-bucket-versioning --bucket "$bucket" --versioning-configuration Status=Enabled

# The lost file: without the delete marker, the version below it counts again.
marker=$(aws s3api list-object-versions --bucket "$bucket" --prefix "$lost" \
  --query 'DeleteMarkers[?IsLatest].VersionId | [0]' --output text)
if [ "$marker" != None ]; then
  aws s3api delete-object --bucket "$bucket" --key "$lost" --version-id "$marker" >/dev/null
fi

# A role for the servers of the page.
if ! have aws iam get-role --role-name price-page-server; then
  aws iam create-role --role-name price-page-server --assume-role-policy-document \
    '{"Version":"2012-10-17","Statement":[{"Effect":"Allow","Principal":{"Service":"ec2.amazonaws.com"},"Action":"sts:AssumeRole"}]}' >/dev/null
fi
aws iam put-role-policy --role-name price-page-server --policy-name read-prices --policy-document \
  '{"Version":"2012-10-17","Statement":[{"Effect":"Allow","Action":"s3:GetObject","Resource":"arn:aws:s3:::acme-price-lists/prices/*"}]}'
if ! have aws iam get-instance-profile --instance-profile-name price-page-server; then
  aws iam create-instance-profile --instance-profile-name price-page-server >/dev/null
fi
# Asked on its own: an earlier run may have been stopped between these two commands.
in_profile=$(aws iam get-instance-profile --instance-profile-name price-page-server \
  --query 'InstanceProfile.Roles[0].RoleName' --output text)
if [ "$in_profile" != price-page-server ]; then
  aws iam add-role-to-instance-profile --instance-profile-name price-page-server --role-name price-page-server
fi

# The template: the script without the key, and the role.
# shellcheck disable=SC2016 # $Default is AWS's word
has_role=$(aws ec2 describe-launch-template-versions --launch-template-name price-page --versions '$Default' \
  --query 'LaunchTemplateVersions[0].LaunchTemplateData.IamInstanceProfile.Name' --output text)
if [ "$has_role" != price-page-server ]; then
  # shellcheck disable=SC2016 # the page's $FILE
  sed -e '/^AWS_/d' -e 's|^curl .*|s3get "$FILE" 2>\&1|' -e 's/with the key/with the role of the server/' \
    ~/price-page/start.sh >"$work/start.sh"
  jq -n --rawfile script "$work/start.sh" \
    '{UserData: ($script | @base64), IamInstanceProfile: {Name: "price-page-server"}}' >"$work/version.json"
  version=$(aws ec2 create-launch-template-version --launch-template-name price-page --source-version 1 \
    --launch-template-data "file://$work/version.json" --query LaunchTemplateVersion.VersionNumber --output text)
  aws ec2 modify-launch-template --launch-template-name price-page --default-version "$version" >/dev/null
fi

# The old key.
for key in $(aws iam list-access-keys --user-name price-page --query 'AccessKeyMetadata[].AccessKeyId' --output text); do
  [ "$key" = None ] || aws iam delete-access-key --user-name price-page --access-key-id "$key"
done

# The link for Karim.
aws s3 presign "s3://$bucket/contracts/karim-2027.txt" --expires-in 43200 >~/link.txt
LEARNER
