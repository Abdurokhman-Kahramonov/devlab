#!/usr/bin/env bash
# Lab 6.2: solves the lab as `learner` would, without questions. Safe to run more than once.
set -euo pipefail
cd /
runuser -l learner -c 'bash -s' <<'LEARNER'
set -euo pipefail
export AWS_ENDPOINT_URL=http://localhost:4566 AWS_REGION=us-east-1 AWS_PAGER=""
work=$(mktemp -d)
trap 'rm -rf "$work"' EXIT
have() { "$@" >/dev/null 2>&1; }
word=$(sed -n 's/^export APP_VERSION=//p' ~/old-server/start.sh)

if [ ! -s ~/.ssh/web-key ]; then
  have aws ec2 delete-key-pair --key-name web-key || true
  (umask 077 && aws ec2 create-key-pair --key-name web-key --key-type ed25519 --query KeyMaterial --output text >~/.ssh/web-key)
fi

group() { aws ec2 describe-security-groups --filters "Name=group-name,Values=$1" --query 'SecurityGroups[0].GroupId' --output text; }
if [ "$(group web)" = None ]; then
  aws ec2 create-security-group --group-name web --description "The app for everybody, SSH from office" >/dev/null
  aws ec2 authorize-security-group-ingress --group-id "$(group web)" --protocol tcp --port 8080 --cidr 0.0.0.0/0 >/dev/null
  aws ec2 authorize-security-group-ingress --group-id "$(group web)" --protocol tcp --port 22 --source-group "$(group office)" >/dev/null
fi

cat >"$work/start.sh" <<FILE
#!/bin/bash
cat >/etc/rc.local <<'END'
#!/bin/bash
PORT=8080 APP_VERSION=$word /opt/go-hello >>/var/log/app.log 2>&1 &
END
chmod 755 /etc/rc.local
/etc/rc.local
FILE
if [ "$(aws ec2 describe-launch-templates --filters Name=launch-template-name,Values=web --query 'length(LaunchTemplates)' --output text)" = 0 ]; then
  jq -n --arg group "$(group web)" --arg data "$(base64 -w0 "$work/start.sh")" \
    '{ImageId: "ami-devlab", InstanceType: "t3.micro", KeyName: "web-key", SecurityGroupIds: [$group], UserData: $data}' >"$work/server.json"
  aws ec2 create-launch-template --launch-template-name web --launch-template-data "file://$work/server.json" >/dev/null
fi

running=$(aws ec2 describe-instances --filters Name=tag:Name,Values=web-1 Name=instance-state-name,Values=pending,running \
  --query 'length(Reservations[])' --output text)
if [ "$running" = 0 ]; then
  aws ec2 run-instances --launch-template LaunchTemplateName=web \
    --tag-specifications 'ResourceType=instance,Tags=[{Key=Name,Value=web-1}]' >/dev/null
fi
LEARNER
