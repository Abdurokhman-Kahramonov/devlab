#!/usr/bin/env bash
# Lab 6.8 check. As in 6.5 it runs OpenTofu only as `learner`, only in a copy of ~/shop-window, and only to plan (devlab_cloud_code).
#   1. A plan with the learner's state has to be empty. So the repairs are in the code, and nothing was changed only by hand.
#   2. The state says which load balancer, which Auto Scaling group and which security groups are meant. Then the check is a visitor of the
#      page, and takes one server away: whoever has repaired only the servers that run has repaired nothing.
#   3. With the role of a server it tries what the role has to do, and what it must not be able to do. Then it is a stranger at the bucket,
#      and somebody with the key from the chat. "Refused" counts only when the emulator proves at that time that it refuses at all
#      (devlab_cloud_enforced, D86).
# What it changes of the learner's: the one server (the group starts a new one, also when the check is killed meanwhile), and with the role
# it tries to write the settings file with exactly the text that it has just read there.
# Its own things are called devlab-check-..., and `cleanup` takes them away, also what a killed check has left.
#
# SSH is only read, "as written": the emulator's packet filter knows no load balancer, so it is off here (D86).
# What nobody answers is unknown, and nothing unknown passes. No part begins when not enough of the 600 seconds is left for it (`room`).
# What waits in the background, or in $(...), gives the check's lock (9) back: a check that is killed must not hold it.
# shellcheck disable=SC2016 # a $ in single quotes belongs to jq, or to the shell of the learner or of a server
# shellcheck source=/dev/null
source /opt/devlab/lib/check.sh
# shellcheck source=/dev/null
source /opt/devlab/lib/cloud.sh
cd / || exit 1

BEGIN=$(devlab_cloud_uptime)
NOTES=/var/lib/devlab/6.8-shop-window-down
BUCKET=acme-settings
URL=$DEVLAB_CLOUD_URL/$BUCKET
SETTINGS=shop-window/2027/settings.env
OTHERS=(tea-room/2027/settings.env shop/db.env)
DIR=""
ASIDE=""

M_PLAN="in a copy of ~/shop-window, tofu plan says \"No changes\""
M_PAGE="the load balancer answers every visitor with the text from the settings"
M_HEAL="the check takes a server away, and the new one answers with this text within 90 seconds"
M_SSH="SSH to the servers is open only for the office's address (as written)"
M_ROLE="the servers' role can read the settings of the shop window, and do nothing else"
M_BUCKET="a stranger gets nothing out of the bucket $BUCKET, and it has no public policy"
M_KEY="the key from ~/evening.txt is refused, and the user helper has no active key"
SLOW="Everything before took too long. Check again in a moment."

# --- Asking ---

# room <seconds>: is there so much time left? The rest up to 600 is for cleaning up.
room() { [ $(($(devlab_cloud_uptime) - BEGIN + $1)) -le 490 ]; }
# go <command...>: in the background.
go() { "$@" 9>&- & }
# ask <file> <aws arguments...>: an answer of AWS. Its errors are in <file>-error, and <file>-rc is 0 when it came. No answer that is asked for
# here can be empty, so an empty one is none.
ask() {
  local file=$DIR/$1
  shift
  devlab_cloud_root "$@" --output json >"$file" 2>"$file-error" && [ -s "$file" ]
  echo $? >"$file-rc"
}
# came <file...>: AWS has answered all of them.
came() {
  local file
  for file in "$@"; do [ "$(cat "$DIR/$file-rc" 2>/dev/null)" = 0 ] || return 1; done
}
# error_of <file>: AWS's code for the error of this answer; empty when there is none.
error_of() { devlab_cloud_error "$DIR/$1-error" 2>/dev/null; }

# code <file> <seconds> <command...>: in the copy, as `learner`, with these limits and settings (devlab_cloud_code).
# shellcheck disable=SC2034 # devlab_cloud_code gets their names
LIMITS=(MemoryMax=1500M MemorySwapMax=0)
# shellcheck disable=SC2034
VALUES=(AWS_ENDPOINT_URL="$DEVLAB_CLOUD_URL" AWS_REGION="$DEVLAB_CLOUD_REGION" AWS_DEFAULT_REGION="$DEVLAB_CLOUD_REGION"
  AWS_EC2_METADATA_DISABLED=true)
code() { devlab_cloud_code "$DIR/$1" "$2" LIMITS VALUES "${@:3}"; }

# facts <jq program>: over the state and the answers of AWS. Nothing when one of them is missing. What the state names is meant: names are free.
# `machines` are the running servers of its Auto Scaling groups.
FACTS='
def of($type): [$state[0] | .. | objects | select(.mode? == "managed" and .type == $type) | .values];
def machines: [of("aws_autoscaling_group")[].name] as $names
  | [$asgs[0].AutoScalingGroups[] | select(.AutoScalingGroupName | IN($names[])) | .Instances[].InstanceId] as $ids
  | [$machines[0].Reservations[].Instances[] | select((.InstanceId | IN($ids[])) and .State.Name == "running")];
def list: if type == "array" then . else [] end;
def rules($ids): [$groups[0].SecurityGroups[] | select(.GroupId | IN($ids[])) | .GroupName as $group | (.IpPermissions | list)[] as $rule
  | ($rule | (.UserIdGroupPairs | list | map(.GroupId)) + (.IpRanges | list | map(.CidrIp)) + (.Ipv6Ranges | list | map(.CidrIpv6))
      + (.PrefixListIds | list | map(.PrefixListId)))[] as $source
  | {$group, $source, all: ($rule.IpProtocol == "-1"), protocol: $rule.IpProtocol, from: $rule.FromPort, to: $rule.ToPort}];
def opens($port): .all or ((.protocol | IN("tcp", "6")) and .from <= $port and .to >= $port);
'
facts() {
  jq -n -r --arg office "$OFFICE" --slurpfile state "$DIR/state" --slurpfile asgs "$DIR/asgs" --slurpfile machines "$DIR/machines" \
    --slurpfile groups "$DIR/groups" "$FACTS $1" 2>/dev/null
}

# look: the servers and the groups, as they are now. 1 when an answer is missing.
look() {
  ask asgs autoscaling describe-auto-scaling-groups
  came asgs || return 1
  ask machines ec2 describe-instances
  came machines || return 1
  ask groups ec2 describe-security-groups
  came groups
}
# settled: every Auto Scaling group has the servers it wants, and they run. After a restart of the VM, or just after a change, that takes a moment.
settled() {
  ask asgs autoscaling describe-auto-scaling-groups
  came asgs && devlab_cloud_machines_ok 0 &&
    jq -e 'all(.AutoScalingGroups[]; (.Instances | length) == .DesiredCapacity and all(.Instances[]; .LifecycleState == "InService"))' "$DIR/asgs"
}

# --- Visitors ---

# visit: one request to the load balancer. STATUS is 000 when nobody answers within 2 seconds; FOUND and HOST are what the app says.
# Its name comes from the learner's state, so nobody is asked where it is: with --resolve it is this VM, whatever the name says.
visit() {
  local text
  rm -f "$DIR/page"
  STATUS=$(
    exec 9>&-
    ulimit -f 100
    curl -q -g -s -m 2 --proto '=http' --noproxy '*' --resolve "$NAME:80:127.0.0.1" -o "$DIR/page" -w '%{http_code}' "http://$NAME/" 2>/dev/null
  )
  FOUND=- HOST=-
  text=$(head -c 200 "$DIR/page" 2>/dev/null | tr -d '\0')
  if [[ $text =~ ^Hello\ from\ go-hello\ ([A-Za-z0-9._-]+)\ on\ ([A-Za-z0-9._-]+)$ ]]; then
    FOUND=${BASH_REMATCH[1]} HOST=${BASH_REMATCH[2]}
  elif [[ $text =~ ^Hello\ from\ go-hello\ on\ [A-Za-z0-9._-]+$ ]]; then
    FOUND=none
  fi
}
# round: who is there now ($DIR/hosts: "<hostname> <id>"), and what twelve visitors get ($DIR/answers: "<status> <text> <hostname>").
# 1 when a server doesn't say its name: it would look like a new one later.
round() {
  local id host
  look || return 1
  : >"$DIR/hosts"
  while read -r id; do
    host=$(exec 9>&-; devlab_cloud_from "$id" hostname 5 2>/dev/null | head -c 200 | devlab_cloud_plain 100)
    [[ $host =~ ^[A-Za-z0-9._-]+$ ]] || return 1
    echo "$host $id" >>"$DIR/hosts"
  done < <(facts 'machines[].InstanceId' | head -n 8)
  : >"$DIR/answers"
  for _ in {1..12}; do visit; echo "$STATUS $FOUND $HOST" >>"$DIR/answers"; done
}
# page_why <answers> <hosts>: what is wrong with them; nothing when all is well.
page_why() {
  local wrong
  wrong=$(awk '$1 != 200 { print $1; exit }' "$1")
  case "$wrong" in
    "") ;;
    000) echo "No answer from http://$NAME within 2 seconds. Does the load balancer have a listener on port 80?"; return ;;
    503) echo "The load balancer says 503: it has no server to send the visitors to. Who is in its target group?"; return ;;
    502 | 504) echo "The load balancer says $wrong: it has sent a visitor on, and at the other end nobody answered. Where does it send them, and what listens there? If you have just applied a change, the new servers need a moment."; return ;;
    *) echo "The load balancer answers with ${wrong}, and not with the page."; return ;;
  esac
  wrong=$(awk -v want="$TEXT" '$2 != want { print $2; exit }' "$1")
  case "$wrong" in
    "") ;;
    -) echo "Something answers, but it isn't the page of the shop window."; return ;;
    none) echo "The app answers, but without a text. start.sh gets it from the settings when a server starts."; return ;;
    *) echo "The page says \"$wrong\", and that isn't the text that Karim has written into s3://$BUCKET/$SETTINGS."; return ;;
  esac
  wrong=$(awk 'FILENAME == ARGV[1] { ours[$1] = 1; next } !($3 in ours) { print $3; exit }' "$2" "$1")
  if [ -n "$wrong" ]; then
    echo "A server answers ($wrong) that doesn't belong to the Auto Scaling group of your code. Did somebody start it by hand? Nobody would bring it back when it is lost."
  fi
}

# --- What the check does while OpenTofu plans ---

# aside: everything that has nothing to do with the learner's code, one after the other; the file `aside` is there when all is asked.
# The control of D86 comes first: at this time the emulator refuses strangers and wrong keys.
aside() {
  local file
  devlab_cloud_enforced
  echo $? >"$DIR/enforced"
  : >"$DIR/stranger"
  for file in "?list-type=2" "/$SETTINGS" "/${OTHERS[0]}" "/${OTHERS[1]}"; do
    echo "$(devlab_cloud_http "$URL$file") $file" >>"$DIR/stranger"
  done
  ask status s3api get-bucket-policy-status --bucket "$BUCKET"
  devlab_cloud_aws "$OLD_ID" "$OLD_SECRET" "" sts get-caller-identity >"$DIR/old-key" 2>"$DIR/old-key-error" && [ -s "$DIR/old-key" ]
  echo $? >"$DIR/old-key-rc"
  ask helper iam list-access-keys --user-name helper
  echo ready >"$DIR/aside"
}
enforced() { [ "$(cat "$DIR/enforced" 2>/dev/null)" = 0 ]; }

# --- The role ---

# try <file> <aws arguments...>: with the role's keys, for `go`; its answer in the file: 0 refused, 1 allowed, 2 nobody knows. As
# devlab_cloud_refused, but it knows an error that only somebody with the right gets: there is no policy to read. Who may read or upload
# something gets at least some JSON, so an empty answer says nothing.
try() {
  local file=$DIR/$1 rc=2
  shift
  ulimit -f 10240
  if devlab_cloud_as role "$@" >"$file-answer" 2>"$file-error"; then
    if [[ $2 == delete-object ]] || [ -s "$file-answer" ]; then rc=1; fi
  else
    case "$(devlab_cloud_error "$file-error")" in
      AccessDenied | AccessDeniedException | UnauthorizedOperation) rc=0 ;;
      NoSuchBucketPolicy) rc=1 ;;
      NoSuchKey) rc=3 ;; # it may look, and the file isn't there
    esac
  fi
  echo "$rc" >"$file"
}
tried() { cat "$DIR/$1" 2>/dev/null; }
# tries <file...>: waits for these answers. 1 when one of them is missing, and then the rest isn't tried.
tries() {
  local file
  for file in "$@"; do devlab_cloud_until 70 test -s "$DIR/$file"; done
  for file in "$@"; do [[ $(tried "$file") == [013] ]] || return 1; done
}
# What the role must not be able to do: "<file> <words>".
CANT=("may-tea read the settings of the tea room" "may-shop read the password of the shop's database" "may-write change the settings"
  "may-new write new files next to the settings" "may-top write files at the top of the bucket" "may-delete delete files next to the settings"
  "may-list list what is in the bucket" "may-policy read the bucket's policy" "may-iam list the users in IAM" "may-ec2 list all servers")
# role_tries: three at a time, because each `aws` needs its own memory. may-write puts the same text there that is there already; what else the
# role writes is found again by its name, and what it deletes has never been there.
role_tries() {
  local name
  name=devlab-check-$(devlab_cloud_random 5)
  go try may-tea s3api get-object --bucket "$BUCKET" --key "${OTHERS[0]}" "$DIR/role-1"
  go try may-shop s3api get-object --bucket "$BUCKET" --key "${OTHERS[1]}" "$DIR/role-2"
  go try may-write s3api put-object --bucket "$BUCKET" --key "$SETTINGS" --body "$DIR/role-0"
  tries may-tea may-shop may-write || return
  go try may-new s3api put-object --bucket "$BUCKET" --key "${SETTINGS%/*}/$name-new"
  go try may-top s3api put-object --bucket "$BUCKET" --key "$name-top"
  go try may-delete s3api delete-object --bucket "$BUCKET" --key "${SETTINGS%/*}/$name-none"
  tries may-new may-top may-delete || return
  go try may-list s3api list-objects-v2 --bucket "$BUCKET"
  go try may-policy s3api get-bucket-policy --bucket "$BUCKET"
  tries may-list may-policy || return
  go try may-iam iam list-users
  go try may-ec2 ec2 describe-instances
  tries may-iam may-ec2
}
# keys <server>: the role's keys, asked for as a program in the server does it, from the metadata address and nowhere else: in its environment a
# server without a role has the root's.
KEYS_SCRIPT='m=http://169.254.169.254/latest; t=$(curl -fsS -m 5 -X PUT $m/api/token -H "x-aws-ec2-metadata-token-ttl-seconds: 60") &&
  curl -fsS -m 5 -H "x-aws-ec2-metadata-token: $t" "$m/meta-data/iam/security-credentials/ROLE" |
  jq -er "[.AccessKeyId, .SecretAccessKey, .Token] | join(\" \")"'
keys() {
  read -r KEY_ID KEY_SECRET KEY_TOKEN < <(exec 9>&-; devlab_cloud_from "$1" "${KEYS_SCRIPT/ROLE/$ROLE}" 15 2>/dev/null | head -c 4000 | tr -d '\0')
  [ -n "$KEY_TOKEN" ]
}
# role_why <server>: what is wrong with its role; nothing when all is well.
role_why() {
  local server=$1 profile entry
  profile=$(facts "machines[] | select(.InstanceId == \"$server\") | .IamInstanceProfile.Arn // \"none\"")
  profile=${profile##*/}
  if [ "$profile" = none ]; then
    echo "The servers have no role any more: the launch template names no instance profile. They need one to read their settings."
    return
  fi
  [[ $profile =~ ^[A-Za-z0-9_+=,.@-]+$ ]] || { echo "$DEVLAB_CLOUD_BROKEN"; return; }
  ask profile iam get-instance-profile --instance-profile-name "$profile"
  came profile || { echo "$DEVLAB_CLOUD_BROKEN"; return; }
  ROLE=$(jq -r '.InstanceProfile.Roles[0].RoleName // "none"' "$DIR/profile" 2>/dev/null)
  if [ "$ROLE" = none ]; then echo "The servers' instance profile $profile has no role in it."; return; fi
  if [[ ! $ROLE =~ ^[A-Za-z0-9_+=,.@-]+$ ]] || ! devlab_cloud_until 30 keys "$server" || ! devlab_cloud_session role \
    "arn:aws:sts::$DEVLAB_CLOUD_ACCOUNT:assumed-role/$ROLE/$server" "$KEY_ID" "$KEY_SECRET" "$KEY_TOKEN" || ! enforced; then
    echo "$DEVLAB_CLOUD_BROKEN"
    return
  fi
  try may-read s3api get-object --bucket "$BUCKET" --key "$SETTINGS" "$DIR/role-0"
  if [ "$(tried may-read)" != 1 ]; then
    # Whoever may read, but not list, can be told "refused" for a missing file. So the root looks whether it is there.
    ask settings s3api head-object --bucket "$BUCKET" --key "$SETTINGS"
    if [ "$(error_of settings)" = 404 ]; then
      echo "The file s3://$BUCKET/$SETTINGS is gone. It has to stay there, with the line TEXT=$TEXT."
    elif [ "$(tried may-read)" = 0 ] && came settings; then
      echo "The role $ROLE may not read s3://$BUCKET/$SETTINGS. That is the settings' place now, and it stays there. What may the role do? It is in your code."
    else
      echo "$DEVLAB_CLOUD_BROKEN"
    fi
    return
  fi
  if ! grep -qxF "TEXT=$TEXT" "$DIR/role-0"; then
    echo "The role can read s3://$BUCKET/$SETTINGS, but somebody has changed the file. It comes from Karim, and he needs it as it was, with the line TEXT=$TEXT."
    return
  fi
  role_tries
  for entry in "${CANT[@]}"; do
    case "$(tried "${entry%% *}")" in
      0) ;;
      1 | 3) echo "The role $ROLE may also ${entry#* }. The page doesn't need that. If somebody gets into a server, he can do all that its role can do."; return ;;
      *) echo "$DEVLAB_CLOUD_BROKEN"; return ;;
    esac
  done
}

# --- Cleaning up ---

# The files that the role could write, with all their versions.
files_back() {
  local list version key rc=0
  if ! list=$(devlab_cloud_root s3api list-object-versions --bucket "$BUCKET" --output json 2>"$DIR/files-error"); then
    # Without the bucket there is nothing, and what a "Deny" for everybody hides, the line about the bucket says.
    [[ $(error_of files) =~ ^(NoSuchBucket|AccessDenied)$ ]]
    return
  fi
  while read -r version key; do
    [ -n "$key" ] || continue
    devlab_cloud_root s3api delete-object --bucket "$BUCKET" --key "$key" --version-id "$version" >/dev/null 2>&1 || rc=1
  done < <(jq -r '((.Versions // []) + (.DeleteMarkers // []))[]
    | select(.Key | test("^(shop-window/2027/)?devlab-check-[0-9a-f]+-(new|top|none)$")) | "\(.VersionId) \(.Key)"' <<<"$list")
  return "$rc"
}
# cleanup: at the beginning and at the end. What devlab_cloud_enforced has made is a user and a bucket.
cleanup() {
  local pid rc=0
  local -a pids=()
  go files_back
  pids+=($!)
  go devlab_cloud_check_back s3
  pids+=($!)
  go devlab_cloud_check_back iam
  pids+=($!)
  for pid in "${pids[@]}"; do wait "$pid" || rc=1; done
  return "$rc"
}
the_end() {
  # shellcheck disable=SC2046 # process ids
  { kill $(jobs -p); wait; } 2>/dev/null
  devlab_cloud_code_back
  cleanup || info "The check could not remove everything it has made (devlab-check-...). The next check does it first."
  rm -rf "${DEVLAB_CLOUD_WORK:?}"
}

# --- Is the cloud there? ---

# After a restart Docker may still be on its way.
if [ "$(systemctl is-active docker)" = activating ]; then devlab_cloud_until 60 systemctl is-active --quiet docker; fi
if ! systemctl is-active --quiet docker || ! devlab_cloud_until 60 devlab_cloud_services_ok; then
  check "the cloud answers" false
  if ! systemctl is-active --quiet docker; then
    info "Docker doesn't run in this VM, and the cloud runs in it: sudo systemctl start docker"
  elif [ -z "$(docker ps -q --filter 'name=^/floci$')" ]; then
    info "The emulator of the cloud doesn't run: docker ps -a, then sudo docker start floci"
  else
    info "The emulator of the cloud doesn't answer as it should. If it stays like this, click Reset."
  fi
  finish
fi
devlab_cloud_alone
TEXT=$(cat "$NOTES/text" 2>/dev/null)
read -r OLD_ID OLD_SECRET 2>/dev/null <"$NOTES/helper-key"
# This VM's own address in the servers' network, as in setup.
OFFICE=$(ip -4 -o addr show to "$DEVLAB_CLOUD_SUBNET" | awk '{ sub("/.*", "", $4); print $4; exit }')/32
if [ -z "$TEXT" ] || [ -z "${OLD_SECRET:-}" ] || [ ! -s "$NOTES/settings" ]; then
  check "the check has its notes from the start of the lab" false
  info "They are gone, or the lab didn't start to its end. Click Reset."
  finish
fi
devlab_cloud_code_back
DIR=$(devlab_cloud_temp folder) || exit 1
trap the_end EXIT
trap 'exit 1' INT TERM HUP
if ! cleanup; then
  check "what an earlier check has left is cleaned up" false
  info "$DEVLAB_CLOUD_BROKEN"
  finish
fi
go aside
ASIDE=$!

# --- The code ---

WHY="" STATE=""
if ! devlab_cloud_code_copy shop-window "$DIR/copy" LIMITS VALUES; then
  WHY="The check can't copy the folder ~/shop-window. Is it there, smaller than 20 MB, and no file in it bigger than 5 MB?"
elif [ ! -f "$DEVLAB_CLOUD_CODE/copy/terraform.tfstate" ]; then
  WHY="There is no terraform.tfstate in ~/shop-window any more. Without it OpenTofu doesn't know what it has built. Is it somewhere else, or is there a terraform.tfstate.backup? If not, click Reset."
elif ! code init 20 bash -c 'tofu init -no-color -input=false >/dev/null && cat .terraform/terraform.tfstate'; then
  WHY="tofu init doesn't work in the copy. $(devlab_cloud_code_errors "$DIR/init")"
elif ! devlab_cloud_code_ours "$DIR/init"; then
  WHY="The code gives the state another place. In this lab it is the file terraform.tfstate in ~/shop-window, so take the backend out of the code."
else
  code plan 45 tofu plan -no-color -input=false -detailed-exitcode
  case $? in
    0) ;;
    2)
      WHY=$(devlab_cloud_code_changes "$DIR/plan")
      WHY="The code and the cloud don't say the same. tofu plan still wants to do something: ${WHY:-other outputs}. Read the whole plan: what it takes away again, somebody has made by hand."
      ;;
    *) WHY="tofu plan doesn't work in the copy. $(devlab_cloud_code_errors "$DIR/plan")" ;;
  esac
  if code state 15 tofu show -json && jq -e .format_version "$DIR/state" >/dev/null 2>&1; then STATE=yes; fi
fi
devlab_cloud_line "$M_PLAN" "$WHY"

# --- The page, the servers, their groups and their role ---

# after_loss: takes the server away that has answered first, and waits for a new one. Its line, and an INFO.
after_loss() {
  local victim started took=0 new="" found="" why=""
  victim=$(awk 'FILENAME == ARGV[1] { id[$1] = $2; next } { print id[$3]; exit }' "$DIR/hosts" "$DIR/answers")
  if [ -z "$victim" ] || ! devlab_cloud_root ec2 terminate-instances --instance-ids "$victim" >/dev/null 2>&1; then
    devlab_cloud_line "$M_HEAL" "$DEVLAB_CLOUD_BROKEN"
    return
  fi
  started=$(devlab_cloud_uptime)
  while [ "$took" -lt 90 ]; do
    visit
    took=$(($(devlab_cloud_uptime) - started))
    if [ "$STATUS" = 200 ] && [ "$HOST" != - ] && ! grep -q "^$HOST " "$DIR/hosts"; then
      new=$HOST found=$FOUND
      break
    fi
    sleep 0.2
  done
  if [ -z "$new" ]; then
    why="After 90 seconds no new server answers. A new one knows only what the launch template and the user data tell it; what somebody has repaired by hand on the old servers isn't there. Look into the newest server: /var/log/cloud-init-output.log and /var/log/shop-window.log"
  elif [ "$found" != "$TEXT" ]; then
    why="The new server answers with \"$found\", and not with the text from the settings."
  fi
  devlab_cloud_line "$M_HEAL" "$why"
  [ -n "$why" ] || info "The new server answered after about $took seconds."
}

servers() {
  local count until why server answer serving=""
  # Nothing here asks AWS again and again when it doesn't answer.
  devlab_cloud_until 45 settled
  if ! came asgs || ! look; then
    devlab_cloud_line "$M_PAGE" "$DEVLAB_CLOUD_BROKEN"
    devlab_cloud_later "the servers, their security groups and their role, for the same reason."
    return
  fi

  count=$(facts 'of("aws_lb") | length')
  NAME=$(facts 'of("aws_lb")[0].dns_name // empty')
  if [ "$count" = 0 ]; then
    devlab_cloud_line "$M_PAGE" "There is no load balancer in the state of ~/shop-window any more. The one from the beginning has to be repaired, not replaced by hand."
  elif [[ $count =~ ^[0-9]+$ ]] && [ "$count" -gt 1 ]; then
    devlab_cloud_line "$M_PAGE" "There are $count load balancers in the state of ~/shop-window. Which one is for the visitors? One is enough."
  elif [ "$count" != 1 ] || [[ ! $NAME =~ ^[A-Za-z0-9.-]+$ ]]; then
    devlab_cloud_line "$M_PAGE" "$DEVLAB_CLOUD_BROKEN"
  elif ! room 90; then
    devlab_cloud_later "the page. $SLOW"
  else
    until=$(($(devlab_cloud_uptime) + 30))
    while :; do
      if round; then why=$(page_why "$DIR/answers" "$DIR/hosts"); else why=$DEVLAB_CLOUD_BROKEN; fi
      if [ -z "$why" ] || [ "$(devlab_cloud_uptime)" -ge "$until" ]; then break; fi
      sleep 1
    done
    devlab_cloud_line "$M_PAGE" "$why"
    [ -n "$why" ] || serving=yes
  fi

  # The role first: it needs a server that runs, whether the page works or not.
  devlab_cloud_until 60 test -s "$DIR/aside"
  server=$(facts 'machines[0].InstanceId // "none"')
  if [ "$server" = none ]; then
    devlab_cloud_later "what the servers' role can do. No server of an Auto Scaling group from your state is running."
  elif ! room 180; then
    devlab_cloud_later "what the servers' role can do. $SLOW"
  elif [[ ! $server =~ ^i-[0-9a-f]+$ ]]; then
    devlab_cloud_line "$M_ROLE" "$DEVLAB_CLOUD_BROKEN"
  else
    devlab_cloud_line "$M_ROLE" "$(exec 9>&-; role_why "$server")"
  fi

  if [ -z "$serving" ]; then
    devlab_cloud_later "what happens when a server is lost. First the page has to be right."
  elif ! room 165; then
    devlab_cloud_later "what happens when a server is lost. $SLOW"
  else
    after_loss
  fi

  # Last: the groups of the new server count, too. "good", or "open <rule>": the first one that lets somebody else in on port 22.
  if ! room 70; then
    devlab_cloud_later "who may use SSH. $SLOW"
    return
  fi
  look
  if ! came asgs machines groups || [[ ! $OFFICE =~ ^[0-9.]+/32$ ]]; then
    devlab_cloud_line "$M_SSH" "$DEVLAB_CLOUD_BROKEN"
    return
  fi
  answer=$(facts '
($groups[0].SecurityGroups | map({(.GroupId): .GroupName}) | add) as $names
| ([of("aws_security_group")[].id] + [machines[].SecurityGroups[].GroupId] | unique) as $ids
| if any($ids[]; $names[.] == null) then error("a group is missing") else
  first(rules($ids)[] | select(opens(22) and .source != $office)
    | "open " + (if .all then "every port" else "\(.protocol) \([.from, .to] | unique | map(tostring) | join("-"))" end)
      + " for " + (if $names[.source] then "the group " + $names[.source] else .source end) + " (in the group " + .group + ")")
  // (if ($ids | length) > 0 then "good" else error("no group") end) end' | devlab_cloud_plain)
  case "$answer" in
    good) why="" ;;
    open\ *) why="SSH is open for others, too: ${answer#open }. Only $OFFICE may use port 22, or nobody. Is this rule in your code? If not, somebody has made it by hand, and tofu plan shows it." ;;
    *) why=$DEVLAB_CLOUD_BROKEN ;;
  esac
  devlab_cloud_line "$M_SSH" "$why"
}
if [ -n "$STATE" ]; then
  servers
else
  devlab_cloud_later "the page, the servers, their security groups and their role. First OpenTofu has to work with ~/shop-window: the check learns from its state which ones are yours."
fi

# --- The bucket and the key ---

# The answers of `aside`; it has had a lot of time by now.
if [ ! -s "$DIR/aside" ] && { ! room 60 || ! devlab_cloud_until 60 test -s "$DIR/aside"; }; then kill "$ASIDE" 2>/dev/null; fi

OPEN=$(sed -n 's/^2[0-9][0-9] //p' "$DIR/stranger" 2>/dev/null | head -n 1)
WHY=""
if ! enforced; then
  WHY=$DEVLAB_CLOUD_BROKEN
elif [ -n "$OPEN" ]; then
  WHY="Somebody without any key gets this: $URL$OPEN. The settings of all programs are in this bucket, also a password. The servers don't need that: they have a role."
elif [ "$(error_of status)" = NoSuchBucket ]; then
  WHY="The bucket $BUCKET is gone, and with it the settings of all of Acme's programs. Only Reset brings it back."
elif [ "$(error_of status)" = AccessDenied ]; then
  WHY="The bucket's policy refuses even the root of the account, with which the check looks into it. Take the \"Deny\" for everybody out of it."
elif [ "$(grep -c '^403 ' "$DIR/stranger" 2>/dev/null)" != 4 ]; then
  WHY=$DEVLAB_CLOUD_BROKEN
elif came status; then
  case "$(jq -r .PolicyStatus.IsPublic "$DIR/status" 2>/dev/null)" in
    false) ;;
    true) WHY="The check didn't get in, but AWS calls the bucket's policy public: it has a door for everybody. Nobody needs it: aws s3api get-bucket-policy --bucket $BUCKET" ;;
    *) WHY=$DEVLAB_CLOUD_BROKEN ;;
  esac
elif [ "$(error_of status)" != NoSuchBucketPolicy ]; then
  WHY=$DEVLAB_CLOUD_BROKEN
fi
devlab_cloud_line "$M_BUCKET" "$WHY"

# Asked twice: a key that lives may be refused everything by a policy, and then it looks like a dead one.
ACTIVE=""
if came helper; then
  ACTIVE=$(jq -r '[.AccessKeyMetadata[] | select(.Status == "Active")] | length' "$DIR/helper" 2>/dev/null)
elif [ "$(error_of helper)" = NoSuchEntity ]; then
  ACTIVE=0
fi
if came old-key; then
  WHY="The key from ~/evening.txt still opens Acme's account. Everybody in the chat has it, and nobody can give a key back. What you have repaired, its owner can break again tonight."
elif [[ $ACTIVE =~ ^[1-9] ]]; then
  WHY="The user helper still has an active key. Nobody at Acme needs one of this user any more, also no new one."
elif enforced && [ "$ACTIVE" = 0 ] && devlab_cloud_is_bad_key "$DIR/old-key-error"; then
  WHY=""
else
  WHY=$DEVLAB_CLOUD_BROKEN
fi
devlab_cloud_line "$M_KEY" "$WHY"

# --- The note ---

# Read as `learner`: it could be a link to anywhere.
NOTE_LINES=$(devlab_cloud_learner bash -c 'test -f ~/postmortem.md && test -s ~/postmortem.md && grep -c "" ~/postmortem.md' | tr -cd 0-9 | cut -c 1-6)
if [ -n "$NOTE_LINES" ]; then
  info "postmortem found: ~/postmortem.md, $NOTE_LINES line(s). Not checked; it's for the team."
else
  info "no postmortem yet: write ~/postmortem.md (what broke, how you found it, how you fixed it, what would prevent it). Not checked, but it is how a team learns from such an evening."
fi
devlab_cloud_end
