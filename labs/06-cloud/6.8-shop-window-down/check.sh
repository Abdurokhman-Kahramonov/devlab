#!/usr/bin/env bash
# Lab 6.8 check. As in 6.5 it runs OpenTofu only as `learner`, only in a copy of ~/shop-window, and only to plan (devlab_cloud_code).
#   1. A plan with the learner's state has to be empty. So the repairs are in the code. But a plan says nothing about a policy that somebody has
#      added by hand to the role or to the bucket, so these are compared with the code.
#   2. The state says which load balancer, which Auto Scaling group and which security groups are meant. Then the check is a visitor of the
#      page, and takes one server away: whoever has repaired only the servers that run has repaired nothing.
#   3. With the role of a server it tries what the role has to do, and what it must not be able to do. It can't try everything, so it reads the
#      role's policies, too. Then it is a stranger at the bucket, and somebody with the key from the chat. "Refused" counts only when the
#      emulator proves at that time that it refuses at all (devlab_cloud_enforced, D86).
# What it changes of the learner's: the one server (the group starts a new one, also when the check is killed meanwhile), the entries of
# servers that are gone, which it takes out of the target groups, and with the role
# it tries to write the settings file with exactly the text that it has just read there.
# Its own things are called devlab-check-..., and `cleanup` takes them away, also what a killed check has left.
#
# The security groups are only read, "as written": the emulator's packet filter knows no load balancer, so it is off here (D86).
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
OLD=shop-window/settings.env
OTHERS=(tea-room/2027/settings.env shop/db.env)
DIR=""
ASIDE=""

M_PLAN="in a copy of ~/shop-window, tofu plan says \"No changes\""
M_PAGE="the load balancer answers every visitor with the text from the settings"
M_HEAL="the check takes a server away, and the new one answers with this text within 90 seconds"
M_SSH="SSH to the servers is open only for the office's address (as written)"
M_DOOR="the servers let the load balancer in on the port of its target group, and no strangers (as written)"
M_ROLE="the servers' role can read the settings of the shop window, and do nothing else"
M_KNOWN="all policies of the servers' role and of the bucket are in the code"
M_BUCKET="a stranger gets nothing out of the bucket $BUCKET, and it has no public policy"
M_KEY="the key from ~/evening.txt is refused, and the user helper has no active key"
SLOW="Everything before took too long. Check again in a moment."
DENIED="The bucket's policy refuses even the root of the account, with which the check looks into it. Take the \"Deny\" for everybody out of it."

# --- Asking ---

# room <seconds>: is there so much time left? Each part asks for its longest time: its own waiting, and the questions of `aws` that can hang (65 s
# each) before it stops: one, or two for the servers and for the role. The rest up to 600 is for the last lines and for cleaning up.
room() { [ $(($(devlab_cloud_uptime) - BEGIN + $1)) -le 490 ]; }
# go <command...>: in the background.
go() { "$@" 9>&- & }
# ask <file> <aws arguments...>: an answer of AWS. Its errors are in <file>-error, and <file>-rc is 0 when it came. No answer that is asked for
# here can be empty, so an empty one is none. 10 MB at most: it lies in the memory. The limit is in a shell of its own, or it would count for
# the whole check from then on.
ask() {
  local file=$DIR/$1
  shift
  (
    exec 9>&-
    ulimit -f 10240
    devlab_cloud_root "$@" --output json >"$file" 2>"$file-error"
  ) && [ -s "$file" ]
  echo $? >"$file-rc"
}
# came <file...>: AWS has answered all of them.
came() {
  local file
  for file in "$@"; do [ "$(cat "$DIR/$file-rc" 2>/dev/null)" = 0 ] || return 1; done
}
# alive: devlab_cloud_line asks this before it gives a reason. It can take 5 s.
alive() { (exec 9>&-; devlab_cloud_services_ok); }
# shellcheck disable=SC2034 # devlab_cloud_line reads it
DEVLAB_CLOUD_ALIVE=alive
# error_of <file>: AWS's code for the error of this answer; empty when there is none.
error_of() { devlab_cloud_error "$DIR/$1-error" 2>/dev/null; }

# code <file> <seconds> <command...>: in the copy, as `learner`, with these limits and settings (devlab_cloud_code). As in 6.5 and 6.7 the limits
# stop direct connections out of this VM; that is no wall against code that wants out.
# shellcheck disable=SC2034 # devlab_cloud_code gets their names
LIMITS=(MemoryMax=1500M MemorySwapMax=0 IPAddressDeny=any IPAddressAllow=localhost "IPAddressAllow=$DEVLAB_CLOUD_SUBNET")
# shellcheck disable=SC2034
VALUES=(AWS_ENDPOINT_URL="$DEVLAB_CLOUD_URL" AWS_REGION="$DEVLAB_CLOUD_REGION" AWS_DEFAULT_REGION="$DEVLAB_CLOUD_REGION"
  AWS_EC2_METADATA_DISABLED=true)
code() { devlab_cloud_code "$DIR/$1" "$2" LIMITS VALUES "${@:3}"; }

# facts <jq program> [more files...]: over the state and the answers of AWS. Nothing when one of them is missing. What the state names is meant:
# names are free. `machines` are the running servers of its Auto Scaling groups.
FACTS='
def of($type): [$state[0] | .. | objects | select(.mode? == "managed" and .type == $type) | .values];
def machines: [of("aws_autoscaling_group")[].name] as $names
  | [$asgs[0].AutoScalingGroups[] | select(.AutoScalingGroupName | IN($names[])) | .Instances[].InstanceId] as $ids
  | [$machines[0].Reservations[].Instances[] | select((.InstanceId | IN($ids[])) and .State.Name == "running")];
def list: if type == "array" then . else [] end;
def rules($ids): [$groups[0].SecurityGroups[] | select(.GroupId | IN($ids[])) | .GroupName as $group | (.IpPermissions | list)[] as $rule
  | ($rule.IpProtocol | tostring | ascii_downcase) as $protocol
  | ($rule | (.UserIdGroupPairs | list | map(.GroupId)) + (.IpRanges | list | map(.CidrIp)) + (.Ipv6Ranges | list | map(.CidrIpv6))
      + (.PrefixListIds | list | map(.PrefixListId)))[] as $source
  | {$group, $source, all: ($protocol == "-1"), $protocol, from: $rule.FromPort, to: $rule.ToPort}];
def opens($port): .all or ((.protocol | IN("tcp", "6")) and .from <= $port and .to >= $port);
def names: $groups[0].SecurityGroups | map({(.GroupId): .GroupName}) | add;
def words($names): (if .all then "every port" else "\(.protocol) \([.from, .to] | unique | map(tostring) | join("-"))" end)
  + " for " + (if $names[.source] then "the group " + $names[.source] else .source end) + " (in the group " + .group + ")";
'
# "good"; "gone <group>": it is in the state, and not in the cloud; or "open <rule>": the first one that lets somebody else in on port 22.
SSH_PROGRAM='
names as $names | of("aws_security_group") as $mine
| ([$mine[].id] + [machines[].SecurityGroups[].GroupId] | unique) as $ids
| [$mine[] | select($names[.id] == null) | .name] as $gone
| if ($gone | length) > 0 then "gone \($gone[0])"
  elif ($ids | length) == 0 or any($ids[]; $names[.] == null) then error("a group is missing")
  else [rules($ids)[] | select(opens(22) and .source != $office)] | if length == 0 then "good" else "open " + (.[0] | words($names)) end end
'
# For the ports of the target groups that the Auto Scaling groups use: "good"; "none": there is no target group; "open <port> <rule>": the first
# rule that lets a stranger in (the office is none); or, when there is none, "closed <port>": a server whose groups together don't let the load
# balancer in. A rule for a whole network lets it in, so it is "open", and not "closed".
DOOR_PROGRAM='
names as $names
| [of("aws_lb")[].security_groups | list | .[]] as $front
| [of("aws_autoscaling_group")[].name] as $mine
| [$asgs[0].AutoScalingGroups[] | select(.AutoScalingGroupName | IN($mine[])) | .TargetGroupARNs | list | .[]] as $used
| of("aws_lb_target_group") as $all
| ([$all[] | select(.arn | IN($used[]))] | if length > 0 then . else $all end | map(.port) | unique) as $ports
| [machines[] | [.SecurityGroups[].GroupId]] as $servers
| if ($servers | length) == 0 or any($servers[][]; $names[.] == null) or any($ports[]; type != "number") then error("something is missing")
  elif ($ports | length) == 0 then "none"
  else [$ports[] as $port | $servers[] | {$port, rules: [rules(.)[] | select(opens($port))]}] as $doors
    | [$doors[] | .port as $port | .rules[] | select(.source | IN($front[], $office) | not) | "open \($port) " + words($names)]
      + [$doors[] | select(any(.rules[]; .source | IN($front[])) | not) | "closed \(.port)"]
    | if length == 0 then "good" else .[0] end end
'
# What belongs to the role $role and to the bucket, and is not in the code: "good" or a list. The state alone isn't enough: OpenTofu also writes
# there what it has only found, into the fields of the role and of the bucket themselves (inline_policy, managed_policy_arns, policy). They count
# only when the code has them, and then the plan has compared them. The resources ..._exclusive for inline policies hold names, and no text.
KNOWN_PROGRAM='
def called($type; $name): [$state[0] | .. | objects | select(.mode? == "managed" and .type == $type and (.values | .name == $name or .bucket == $name)) | .name];
def coded($type; $names; $part): any($config[0].configuration | .. | objects | select(.mode? == "managed" and .type? == $type and (.name | IN($names[])));
  .expressions[$part] != null);
called("aws_iam_role"; $role) as $roles | called("aws_s3_bucket"; $bucket) as $buckets
| [of("aws_iam_role_policy")[] | select(.role == $role) | .name] as $texts
| ([of("aws_iam_role_policy_attachment")[] | select(.role == $role) | .policy_arn]
    + [of("aws_iam_policy_attachment")[] | select(.roles | list | any(. == $role)) | .policy_arn]
    + [of("aws_iam_role_policy_attachments_exclusive")[] | select(.role_name == $role) | .policy_arns | list | .[]]) as $hung
| [of("aws_iam_policy")[].arn] as $policies
| [ (if any(of("aws_iam_instance_profile")[]; .name == $profile) then empty else "the instance profile \($profile)" end),
    (if ($roles | length) == 0 then "the role \($role)" else
      ($inline[0].PolicyNames[] | select((IN($texts[]) or coded("aws_iam_role"; $roles; "inline_policy")) | not) | "the policy \(.) in the role \($role)"),
      ($attached[0].AttachedPolicies[] | .PolicyName as $name | .PolicyArn
        | if (IN($hung[]) or coded("aws_iam_role"; $roles; "managed_policy_arns")) | not then "the policy \($name), attached to the role \($role)"
          elif startswith("arn:aws:iam::aws:") or IN($policies[]) then empty
          else "the text of the policy \($name)" end) end),
    (if $policy == "no" or any(of("aws_s3_bucket_policy")[]; .bucket == $bucket) or coded("aws_s3_bucket"; $buckets; "policy") then empty
      else "the policy of the bucket \($bucket)" end)
  ] | if length == 0 then "good" else join("; ") end
'
# What the role $role may do, as its policies say, after KNOWN_PROGRAM has found all of them in the code: "good", or what is more than reading. One
# right can be tried only with a call of its own, and AWS has thousands. Reading is every s3:Get... on the files of the shop window, at their new or
# their old place. GetObject on the bucket itself is often written beside it, and it gives nothing. A condition only takes something away.
ALLOWS_PROGRAM='
def many: if type == "array" then .[] else . end;
def reads($action; $resource): ($action | ascii_downcase) as $a | "arn:aws:s3:::\($bucket)" as $arn
  | (($a | test("^s3:(get|headobject$)")) and ($resource | startswith($arn + "/shop-window")))
    or (($a | test("^s3:(get|head)object")) and $resource == $arn);
[ ($inline[0].PolicyNames[] as $name | {$name, text: ([(of("aws_iam_role_policy")[] | select(.role == $role and .name == $name)),
      (of("aws_iam_role")[] | select(.name == $role) | .inline_policy | list | .[] | select(.name == $name))][0].policy)}),
  ($attached[0].AttachedPolicies[] | .PolicyArn as $arn
    | {name: .PolicyName, aws: ($arn | startswith("arn:aws:iam::aws:")), text: ([of("aws_iam_policy")[] | select(.arn == $arn)][0].policy)})
  | .name as $name
  | if .aws then "all that AWS has written into its policy \($name)"
    else (.text | fromjson | .Statement // error("no statement") | many | select(.Effect == "Allow"))
      | if has("NotAction") or has("NotResource") then "all but a few things"
        else (.Resource | many) as $resource | (.Action | many) as $action | select(reads($action; $resource) | not) | "\($action) on \($resource)" end
      | "\(.) (in the policy \($name))" end
] | if length == 0 then "good" else .[:3] | join("; ") end
'
facts() {
  local program=$1 file
  local -a files=()
  shift
  for file in state asgs machines groups "$@"; do files+=(--slurpfile "$file" "$DIR/$file"); done
  timeout 20 jq -n -r --arg office "$OFFICE" --arg bucket "$BUCKET" --arg role "${ROLE:-}" --arg profile "${PROFILE:-}" --arg policy "${POLICY:-}" \
    "${files[@]}" "$FACTS $program" 2>/dev/null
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
  came asgs && (exec 9>&-; devlab_cloud_machines_ok 0) &&
    jq -e 'all(.AutoScalingGroups[]; (.Instances | length) == .DesiredCapacity and all(.Instances[]; .LifecycleState == "InService"))' "$DIR/asgs"
}

# --- Visitors ---

# visit: one request to the load balancer. STATUS is 000 when nobody answers within 2 seconds; FOUND and HOST are what the app says.
# Its name comes from the learner's state, so nobody is asked where it is: with --resolve it is this VM. That holds only for a real name: curl takes
# a number like 2852039166 for an address and goes there, and a "-" at the beginning means something else to --resolve. So `servers` lets only
# a name of LB_NAME through.
LB_NAME='^[A-Za-z0-9][A-Za-z0-9.-]*\.localhost\.floci\.io$'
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
  elif [[ $text =~ ^Hello\ from\ go-hello\ on\ ([A-Za-z0-9._-]+)$ ]]; then
    FOUND=none HOST=${BASH_REMATCH[1]}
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
  done < <(facts 'machines[].InstanceId')
  : >"$DIR/answers"
  for _ in {1..12}; do visit; echo "$STATUS $FOUND $HOST" >>"$DIR/answers"; done
}
REFRESH="Did tofu apply end with an error about CancelInstanceRefresh? Then replace the servers by hand, as the README says under \"Good to know\"."
# page_why <answers> <hosts>: what is wrong with them; nothing when all is well.
page_why() {
  local wrong
  wrong=$(awk '$1 != 200 { print $1; exit }' "$1")
  case "$wrong" in
    "") ;;
    000) echo "No answer from http://$NAME within 2 seconds. Does the load balancer have a listener on port 80?"; return ;;
    503) echo "The load balancer says 503: it has no server to send the visitors to. Who is in its target group?"; return ;;
    502 | 504) echo "The load balancer says $wrong: it has sent a visitor on, and at the other end nobody answered. Where does it send them, and what listens there? If you have just applied a change, the new servers need a moment. $REFRESH"; return ;;
    *) echo "The load balancer answers with ${wrong}, and not with the page."; return ;;
  esac
  wrong=$(awk -v want="$TEXT" '$2 != want { print $2; exit }' "$1")
  case "$wrong" in
    "") ;;
    -) echo "Something answers, but it isn't the page of the shop window."; return ;;
    none) echo "The app answers, but without a text. start.sh gets it from the settings when a server starts. $REFRESH"; return ;;
    *) echo "The page says \"$wrong\", and that isn't the text that Karim has written into s3://$BUCKET/$SETTINGS."; return ;;
  esac
  wrong=$(awk 'FILENAME == ARGV[1] { ours[$1] = 1; next } !($3 in ours) { print $3; exit }' "$2" "$1")
  if [ -n "$wrong" ]; then
    echo "A server answers ($wrong) that doesn't belong to the Auto Scaling group of your code. Did somebody start it by hand? Nobody would bring it back when it is lost."
  fi
}

# --- What the check does while OpenTofu plans ---

# aside: everything that has nothing to do with the learner's code, one after the other; the file `aside` is there when all is asked.
# The old copy of the settings comes first, because the page waits for this answer. Before all that is refused comes the control of D86: at this
# time the emulator refuses strangers and wrong keys.
aside() {
  local file
  ask old s3api head-object --bucket "$BUCKET" --key "$OLD"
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
# old_why: is there a copy of the settings at their old place? Then nobody can see from outside which file the page has read.
old_why() {
  if came old; then
    echo "The page is right today, but there is a copy of the settings at the old place again: s3://$BUCKET/$OLD. The servers may be reading this one, and then Karim's next change never gets to the page. The settings are at s3://$BUCKET/$SETTINGS and nowhere else: start.sh and the role have to say so, and the copy has to go."
    return
  fi
  case "$(error_of old)" in
    404 | NoSuchBucket) ;;
    403 | AccessDenied) echo "$DENIED" ;;
    *) echo "$DEVLAB_CLOUD_BROKEN" ;;
  esac
}
# text_why: does the text stand in the user data of a launch template, packed or not? Then the page doesn't get it from the settings. A line that is
# only a comment doesn't count. The text itself is never printed here: it would be the answer.
text_why() {
  local list line
  list=$(facts 'of("aws_launch_template")[].user_data | strings | gsub("\\s"; "")') || { echo "$DEVLAB_CLOUD_BROKEN"; return; }
  while read -r line; do
    base64 -d <<<"$line" 2>/dev/null | head -c 100000 >"$DIR/data"
    if { cat "$DIR/data"; echo; gzip -dc <"$DIR/data" | head -c 1000000; } 2>/dev/null | grep -av '^[[:space:]]*#' | grep -aqF -- "$TEXT"; then
      echo "The page is right today, but its text is written into the user data of the launch template. Then Karim's next change in the settings never gets to the page. A server has to read the text from s3://$BUCKET/$SETTINGS when it starts."
      return
    fi
  done <<<"$list"
}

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
  "may-new write new files next to the settings" "may-top write files at the top of the bucket" "may-tea-new write files for the tea room"
  "may-delete delete files next to the settings" "may-list list what is in the bucket" "may-list-own list what is in the folder shop-window"
  "may-policy read the bucket's policy" "may-iam list the users in IAM" "may-ec2 list all servers")
# role_tries: three at a time, because each `aws` needs its own memory. may-write puts the same text there that is there already; what else the
# role writes is found again by its name (files_back), and what it deletes has never been there.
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
  # A policy can allow a list for one folder only (s3:prefix), so it is tried with and without.
  go try may-list s3api list-objects-v2 --bucket "$BUCKET"
  go try may-list-own s3api list-objects-v2 --bucket "$BUCKET" --prefix shop-window/
  go try may-policy s3api get-bucket-policy --bucket "$BUCKET"
  tries may-list may-list-own may-policy || return
  go try may-tea-new s3api put-object --bucket "$BUCKET" --key "${OTHERS[0]%/*}/$name-tea"
  go try may-iam iam list-users
  go try may-ec2 ec2 describe-instances
  tries may-tea-new may-iam may-ec2
}
# keys <server>: the role's keys, asked for as a program in the server does it, from the metadata address and nowhere else: in its environment a
# server without a role has the root's. The token goes through stdin: a command line can be read by everybody on the server.
KEYS_SCRIPT='m=http://169.254.169.254/latest; t=$(curl -fsS -m 5 -X PUT $m/api/token -H "x-aws-ec2-metadata-token-ttl-seconds: 60") &&
  curl -fsS -m 5 -H @- "$m/meta-data/iam/security-credentials/ROLE" <<<"x-aws-ec2-metadata-token: $t" |
  jq -er "[.AccessKeyId, .SecretAccessKey, .Token] | join(\" \")"'
keys() {
  read -r KEY_ID KEY_SECRET KEY_TOKEN < <(exec 9>&-; devlab_cloud_from "$1" "${KEYS_SCRIPT/ROLE/$ROLE}" 15 2>/dev/null | head -c 4000 | tr -d '\0')
  [ -n "$KEY_TOKEN" ]
}
# role_of <server>: sets PROFILE and ROLE; "none" when there is none, and empty when nobody knows. GONE=yes: the server names a profile that
# has been deleted. A name may begin with "-", so `aws` gets it with
# a "=" before it.
role_of() {
  local name='^[A-Za-z0-9_+=,.@-]+$'
  ROLE="" GONE=""
  PROFILE=$(facts "machines[] | select(.InstanceId == \"$1\") | .IamInstanceProfile.Arn // \"none\"")
  PROFILE=${PROFILE##*/}
  if [ "$PROFILE" = none ]; then ROLE=none; fi
  if [ "$PROFILE" = none ] || [[ ! $PROFILE =~ $name ]]; then return; fi
  ask profile iam get-instance-profile --instance-profile-name="$PROFILE"
  if [ "$(error_of profile)" = NoSuchEntity ]; then ROLE=none GONE=yes; fi
  came profile || return
  ROLE=$(jq -r '.InstanceProfile.Roles[0].RoleName // "none"' "$DIR/profile" 2>/dev/null)
  [[ $ROLE =~ $name ]] || ROLE=""
}
# role_why <server>: what is wrong with its role (after role_of); nothing when all is well.
role_why() {
  local server=$1 entry
  if [ "$PROFILE" = none ]; then
    echo "The servers have no role any more: the launch template names no instance profile. They need one to read their settings."
    return
  fi
  if [ -n "$GONE" ]; then
    echo "The servers name the instance profile $PROFILE, and it doesn't exist any more. Your code needs an instance profile with the role in it, and the launch template has to name that one. After tofu apply only new servers have it."
    return
  fi
  if [ "$ROLE" = none ]; then echo "The servers' instance profile $PROFILE has no role in it."; return; fi
  if [ -z "$ROLE" ] || ! devlab_cloud_until 30 keys "$server" || ! devlab_cloud_session role \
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

# known_why: what of the role (after role_of) and of the bucket isn't in the code; nothing when all of it is.
known_why() {
  local answer by_hand=""
  ask inline iam list-role-policies --role-name="$ROLE"
  came inline || { echo "$DEVLAB_CLOUD_BROKEN"; return; }
  ask attached iam list-attached-role-policies --role-name="$ROLE"
  came attached || { echo "$DEVLAB_CLOUD_BROKEN"; return; }
  # `aside` has asked for the bucket's policy. One that refuses even the root is a policy, too.
  case "$(error_of status)" in
    NoSuchBucketPolicy | NoSuchBucket) POLICY=no ;;
    AccessDenied) POLICY=yes ;;
    *)
      came status || { echo "$DEVLAB_CLOUD_BROKEN"; return; }
      POLICY=yes
      ;;
  esac
  answer=$(facts "$KNOWN_PROGRAM" config inline attached | devlab_cloud_plain)
  case "$answer" in
    good) ;;
    "") echo "$DEVLAB_CLOUD_BROKEN" ;;
    *)
      # What AWS has already, tofu apply can't make: "already exists". So first it has to go, and here is how.
      if [[ $answer == *" in the role "* ]]; then by_hand+=", aws iam delete-role-policy"; fi
      if [[ $answer == *", attached to the role "* || $answer == *"the text of the policy "* ]]; then
        by_hand+=", aws iam detach-role-policy and then, when it is no policy of AWS itself, aws iam delete-policy"
      fi
      if [[ $answer == *"the policy of the bucket "* ]]; then by_hand+=", aws s3api delete-bucket-policy"; fi
      # Each only for what is really made by hand: a profile by hand can have the role of the code in it.
      if [[ "; $answer" == *"; the instance profile "* ]]; then
        by_hand+=", aws iam remove-role-from-instance-profile and then aws iam delete-instance-profile"
      fi
      if [[ "; $answer" == *"; the role "* ]]; then by_hand+=", aws iam delete-role, when it is in no instance profile and has no policies any more"; fi
      echo "This isn't in the code of ~/shop-window: $answer. Somebody has made it by hand, and tofu plan doesn't show such a thing. Whoever builds the shop window again from the code won't have it. First delete it by hand (${by_hand#, }). If it is needed, then write it into the code, and tofu apply makes it again. Without the deleting, tofu apply can say \"already exists\". The other way is to keep it: write it into the code, and take it over with tofu import before you apply."
      ;;
  esac
}
# allows_why: what the role may do besides reading, as its policies say (after known_why, when it has found nothing); nothing when all is well.
allows_why() {
  local answer
  answer=$(facts "$ALLOWS_PROGRAM" inline attached | devlab_cloud_plain)
  case "$answer" in
    good) ;;
    "") echo "$DEVLAB_CLOUD_BROKEN" ;;
    *) echo "The role $ROLE can read the settings, but its policies allow more (as written): $answer. The page only reads its own settings. If somebody gets into a server, he can do all that its role can do." ;;
  esac
}

# --- The security groups ---

# door_why <answer of DOOR_PROGRAM>
door_why() {
  local port
  read -r _ port _ <<<"$1"
  case "$1" in
    good) ;;
    none) echo "There is no target group in the state of ~/shop-window. Which one does the load balancer use? It has to be in the code." ;;
    closed\ *) echo "The target group sends the visitors to port $port of the servers, but the servers' security group doesn't let the load balancer in there. This emulator doesn't look at that. On the real AWS every visitor would get a 504. The rule needs this port, and the group of the load balancer as its source." ;;
    open\ *) echo "Port $port of the servers is open for others, too: ${1#open "$port" }. On the real AWS they would get past the load balancer. Only the load balancer needs this port, so the source of the rule has to be its group, and not a range of addresses. Is this rule in your code? If not, somebody has made it by hand: delete it." ;;
    *) echo "$DEVLAB_CLOUD_BROKEN" ;;
  esac
}
# ssh_why <answer of SSH_PROGRAM>
ssh_why() {
  case "$1" in
    good) ;;
    gone\ *) echo "The security group ${1#gone } is in the state of ~/shop-window, but not in the cloud any more: somebody has deleted it by hand. tofu apply makes it again." ;;
    open\ *) echo "SSH is open for others, too: ${1#open }. Only $OFFICE may use port 22, or nobody. Is this rule in your code? If not, somebody has made it by hand. When the group has its rules inside, as blocks, tofu apply takes it away; otherwise delete it by hand, too." ;;
    *) echo "$DEVLAB_CLOUD_BROKEN" ;;
  esac
}

# --- Cleaning up ---

# The files that the role could write, with all their versions. The list has a limit, as in `ask`.
files_back() {
  local list version key rc=0
  if ! (
    exec 9>&-
    ulimit -f 10240
    devlab_cloud_root s3api list-object-versions --bucket "$BUCKET" --output json >"$DIR/files" 2>"$DIR/files-error"
  ); then
    # Without the bucket there is nothing, and what a "Deny" for everybody hides, the line about the bucket says.
    [[ $(error_of files) =~ ^(NoSuchBucket|AccessDenied)$ ]]
    return
  fi
  list=$(jq -r '((.Versions // []) + (.DeleteMarkers // []))[]
    | select(.Key | test("^(shop-window/2027/|tea-room/2027/)?devlab-check-[0-9a-f]+-(new|top|none|tea)$")) | "\(.VersionId) \(.Key)"' \
    "$DIR/files" 2>/dev/null) || return 1
  while read -r version key; do
    [ -n "$key" ] || continue
    devlab_cloud_root s3api delete-object --bucket "$BUCKET" --key "$key" --version-id "$version" >/dev/null 2>&1 || rc=1
  done <<<"$list"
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
if [ -z "$TEXT" ] || [ -z "${OLD_SECRET:-}" ]; then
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

# STATE: OpenTofu can read the state. CONFIG: it could plan, and $DIR/config has that plan with the code in it.
WHY="" STATE="" CONFIG=""
if ! devlab_cloud_code_copy shop-window "$DIR/copy" LIMITS VALUES; then
  WHY="The check can't copy the folder ~/shop-window. Is it there, smaller than 20 MB, and no file in it bigger than 5 MB?"
elif [ ! -f "$DEVLAB_CLOUD_CODE/copy/terraform.tfstate" ]; then
  WHY="There is no terraform.tfstate in ~/shop-window any more. Without it OpenTofu doesn't know what it has built. Is it somewhere else, or is there a terraform.tfstate.backup? If not, click Reset."
elif ! code init 20 bash -c 'tofu init -no-color -input=false >/dev/null && cat .terraform/terraform.tfstate'; then
  WHY="tofu init doesn't work in the copy. $(devlab_cloud_code_errors "$DIR/init")"
elif ! devlab_cloud_code_ours "$DIR/init"; then
  WHY="The code gives the state another place. In this lab it is the file terraform.tfstate in ~/shop-window, so take the backend out of the code."
else
  code plan 45 tofu plan -no-color -input=false -detailed-exitcode -out=devlab-check.plan
  case $? in
    0) CONFIG=yes ;;
    2)
      CONFIG=yes
      WHY=$(devlab_cloud_code_changes "$DIR/plan")
      WHY="The code and the cloud don't say the same. tofu plan still wants to do something: ${WHY:-other outputs}. Either tofu apply is missing, or somebody has changed the cloud by hand. Read the whole plan before you apply it."
      ;;
    *) WHY="tofu plan doesn't work in the copy. $(devlab_cloud_code_errors "$DIR/plan")" ;;
  esac
  if [ -n "$CONFIG" ]; then code config 15 tofu show -json devlab-check.plan; fi
  if code state 15 tofu show -json && timeout 20 jq -e .format_version "$DIR/state" >/dev/null 2>&1; then STATE=yes; fi
fi
devlab_cloud_line "$M_PLAN" "$WHY"

# --- The page, the servers, their groups and their role ---

# forget <id>: after this server was taken away. Until the entries of all servers that are gone are out (0 in the file `forgotten`), an answer of a
# new server says nothing: it can come through an entry that was made by hand for an old one.
forget() {
  devlab_cloud_forget_targets "$1" "$DIR/machines-before"
  echo $? >"$DIR/forgetting"
  mv "$DIR/forgetting" "$DIR/forgotten"
}
# after_loss: takes the server away that has answered first, and waits for a new one. Its line, and an INFO.
after_loss() {
  local victim started took=0 new="" found="" why="" ready=""
  victim=$(awk 'FILENAME == ARGV[1] { id[$1] = $2; next } { print id[$3]; exit }' "$DIR/hosts" "$DIR/answers")
  [ -z "$victim" ] || ask loss ec2 terminate-instances --instance-ids "$victim"
  if [ -z "$victim" ] || ! came loss; then
    devlab_cloud_line "$M_HEAL" "$DEVLAB_CLOUD_BROKEN"
    return
  fi
  started=$(devlab_cloud_uptime)
  cp "$DIR/machines" "$DIR/machines-before"
  go forget "$victim" >/dev/null 2>&1
  while [ "$took" -lt 90 ]; do
    [ "$(cat "$DIR/forgotten" 2>/dev/null)" != 0 ] || ready=yes
    visit
    took=$(($(devlab_cloud_uptime) - started))
    if [ -n "$ready" ] && [ "$STATUS" = 200 ] && [ "$HOST" != - ] && ! grep -q "^$HOST " "$DIR/hosts"; then
      new=$HOST found=$FOUND
      break
    fi
    sleep 0.2
  done
  if [ -z "$ready" ]; then
    why=$DEVLAB_CLOUD_BROKEN
  elif [ "$found" = none ]; then
    why="The new server answers, but its app has no text. start.sh gets it from the settings when a server starts."
  elif [ -z "$new" ]; then
    why="After 90 seconds no new server answers. What somebody has repaired by hand, on the old servers or in the target group, doesn't count for a new one. Has the group started one? aws autoscaling describe-scaling-activities. On which port does the target group send visitors to it? aws elbv2 describe-target-health --target-group-arn ... Does the app listen on that port? The newest server says why not, in /var/log/cloud-init-output.log and /var/log/shop-window.log"
  elif [ "$found" != "$TEXT" ]; then
    why="The new server answers with \"$found\", and not with Karim's text, \"$TEXT\"."
  fi
  devlab_cloud_line "$M_HEAL" "$why"
  [ -n "$why" ] || info "The new server answered after about $took seconds."
}

servers() {
  local count many until why known later server ssh serving=""
  # 45 s of waiting, and a question that hangs at its end, and another one in `look`.
  if ! room 175; then
    devlab_cloud_later "the page, the servers, their security groups and their role. $SLOW"
    return
  fi
  # Nothing here asks AWS again and again when it doesn't answer.
  devlab_cloud_until 45 settled
  if ! came asgs || ! look; then
    devlab_cloud_line "$M_PAGE" "$DEVLAB_CLOUD_BROKEN"
    devlab_cloud_later "the servers, their security groups and their role, for the same reason."
    return
  fi

  count=$(facts 'of("aws_lb") | length')
  many=$(facts 'machines | length')
  NAME=$(facts 'of("aws_lb")[0].dns_name // empty')
  if [ "$count" = 0 ]; then
    devlab_cloud_line "$M_PAGE" "There is no load balancer in the state of ~/shop-window any more. The one from the beginning has to be repaired, not replaced by hand."
  elif [[ $count =~ ^[0-9]+$ ]] && [ "$count" -gt 1 ]; then
    devlab_cloud_line "$M_PAGE" "There are $count load balancers in the state of ~/shop-window. Which one is for the visitors? One is enough."
  elif [ "$count" != 1 ] || [[ ! $NAME =~ $LB_NAME || ! $many =~ ^[0-9]+$ ]]; then
    devlab_cloud_line "$M_PAGE" "$DEVLAB_CLOUD_BROKEN"
  elif [ "$many" -gt 20 ]; then # each one is asked for its name, and that takes time
    devlab_cloud_line "$M_PAGE" "Your Auto Scaling group has $many servers. The check can ask 20 at most, and two are enough for this page: desired_capacity."
  elif ! room 160; then # 30 s, a last round of 65 at most, and 60 for `aside`
    devlab_cloud_later "the page. $SLOW"
  else
    until=$(($(devlab_cloud_uptime) + 30))
    while :; do
      if round; then why=$(page_why "$DIR/answers" "$DIR/hosts"); else why=$DEVLAB_CLOUD_BROKEN; fi
      if [ -z "$why" ] || [ "$(devlab_cloud_uptime)" -ge "$until" ]; then break; fi
      sleep 1
    done
    if [ -z "$why" ]; then
      serving=yes
      devlab_cloud_until 60 test -s "$DIR/old-rc"
      why=$(old_why)
      [ -n "$why" ] || why=$(text_why)
    fi
    devlab_cloud_line "$M_PAGE" "$why"
  fi

  # The role first: it needs a server that runs, whether the page works or not.
  if room 60; then devlab_cloud_until 60 test -s "$DIR/aside"; fi
  server=$(facts 'machines[0].InstanceId // "none"')
  if [ "$server" = none ]; then
    devlab_cloud_later "what the servers' role can do. No server of an Auto Scaling group from your state is running."
  elif ! room 180; then
    devlab_cloud_later "what the servers' role can do. $SLOW"
  elif [[ ! $server =~ ^i-[0-9a-f]+$ ]]; then
    devlab_cloud_line "$M_ROLE" "$DEVLAB_CLOUD_BROKEN"
  else
    role_of "$server"
    why=$(exec 9>&-; role_why "$server") known="" later=""
    if [ "$ROLE" = none ]; then
      later="The servers have no role."
    elif [ -z "$CONFIG" ]; then
      later="First tofu plan has to work."
    elif ! room 70; then
      later=$SLOW
    elif [ -z "$ROLE" ]; then
      known=$DEVLAB_CLOUD_BROKEN
    else
      known=$(exec 9>&-; known_why)
      # Only when all of them are in the code, the state has their texts.
      [ -n "$why$known" ] || why=$(allows_why)
    fi
    devlab_cloud_line "$M_ROLE" "$why"
    if [ -n "$later" ]; then
      devlab_cloud_later "whether all policies are in the code. $later"
    else
      devlab_cloud_line "$M_KNOWN" "$known"
    fi
  fi

  if [ -z "$serving" ]; then
    devlab_cloud_later "what happens when a server is lost. First the page has to be right."
  elif ! room 165; then
    devlab_cloud_later "what happens when a server is lost. $SLOW"
  else
    after_loss
  fi

  # Last: the groups of the new server count, too.
  if ! room 70; then
    devlab_cloud_later "what the security groups say. $SLOW"
    return
  fi
  look
  if ! came asgs machines groups || [[ ! $OFFICE =~ ^[0-9.]+/32$ ]]; then
    devlab_cloud_line "$M_SSH" "$DEVLAB_CLOUD_BROKEN"
    return
  fi
  ssh=$(facts "$SSH_PROGRAM" | devlab_cloud_plain)
  devlab_cloud_line "$M_SSH" "$(ssh_why "$ssh")"
  # Only when the page works: before that the learner is still looking for the right port, and this line would tell him.
  if [ -z "$serving" ]; then
    devlab_cloud_later "whether the security groups let the load balancer in. First the page has to be right."
  elif [[ $ssh == gone\ * ]]; then
    devlab_cloud_later "whether the security groups let the load balancer in. One of them is missing."
  else
    devlab_cloud_line "$M_DOOR" "$(door_why "$(facts "$DOOR_PROGRAM" | devlab_cloud_plain)")"
  fi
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
  WHY=$DENIED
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
NOTE_LINES=$(exec 9>&-; devlab_cloud_learner bash -c 'test -f ~/postmortem.md && test -s ~/postmortem.md && grep -c "" ~/postmortem.md' | tr -cd 0-9 | cut -c 1-6)
if [ -n "$NOTE_LINES" ]; then
  info "postmortem found: ~/postmortem.md, $NOTE_LINES line(s). Not checked; it's for the team."
else
  info "no postmortem yet: write ~/postmortem.md (what broke, how you found it, how you fixed it, what would prevent it). Not checked, but it is how a team learns from such an evening."
fi
devlab_cloud_end
