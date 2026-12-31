#!/usr/bin/env bash
# Lab 6.8: solves the lab as `learner` would, without questions. Safe to run more than once. After a hard kill (kill -9) during an apply
# run setup.sh first: then something can be in the cloud that isn't in the state, and the next apply says "already exists".
set -euo pipefail
cd /
runuser -l learner -c 'bash -s' <<'LEARNER'
set -euo pipefail
export AWS_ENDPOINT_URL=http://localhost:4566 AWS_REGION=us-east-1 AWS_PAGER="" AWS_EC2_METADATA_DISABLED=true TF_CLI_CONFIG_FILE=/etc/tofu.rc
cd ~/shop-window

# The port of the target group, the typing error in the user data, and the place that the role may read. All three in the code.
sed -i 's/^  port                 = 8000$/  port                 = 8080/' servers.tf
sed -i 's/shop-widnow/shop-window/' start.sh
sed -i 's#}/shop-window/settings\.env"#}/shop-window/2027/settings.env"#' role.tf
# The same apply takes away the rule for SSH that isn't in the code.
tofu init -no-color -input=false </dev/null >/dev/null
tofu apply -no-color -input=false -auto-approve </dev/null

# The key that went round in the chat.
for key in $(aws iam list-access-keys --user-name helper --query 'AccessKeyMetadata[].AccessKeyId' --output text); do
  [ "$key" = None ] || aws iam delete-access-key --user-name helper --access-key-id "$key"
done

cat >~/postmortem.md <<'NOTE'
# The shop window was down for one evening

What visitors saw: an error of the load balancer instead of the page.

What was wrong, from the outside to the inside:
1. The target group sent to port 8000, the app listens on 8080. (Seen in the target group.)
2. A typing error in start.sh: new servers stopped before the app. (/var/log/cloud-init-output.log)
3. The role could read only the old place of the settings. (/var/log/shop-window.log: 403)
4. SSH was open for the whole world, made by hand. (tofu plan)
5. The key of helper was in the chat. Deleted.

Next time: read the plan, try a change on one server first, and never send a key.
NOTE

# servers: waits until twelve answers in a row come from two servers, all with the same text.
url=$(tofu output -raw url)
for _ in $(seq 120); do
  answers=$(for _ in $(seq 12); do curl -s -m 2 "$url" || true; done)
  if [ "$(grep -c '^Hello from go-hello winter-sale-[0-9a-f]* on ' <<<"$answers")" = 12 ] && [ "$(sort -u <<<"$answers" | wc -l)" = 2 ]; then
    echo "The shop window is back."
    exit 0
  fi
  sleep 1
done
echo "Two servers don't answer with the text." >&2
exit 1
LEARNER
