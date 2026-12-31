#!/usr/bin/env bash
# Lab 6.5 check. It runs OpenTofu on code that the learner has written. So that never happens as root, and never in the learner's folder:
# `learner` himself copies ~/shop-window, and runs tofu in the copy (function `code`). Whatever a provider, a data source or a setting in
# ~/.aws starts there has only his own rights. The check only plans, it never applies.
#   1. A plan with the learner's state has to be empty.
#   2. An empty plan says nothing about things that were made by hand, so what is in the network is compared with the state.
#   3. And it hides what `ignore_changes` hides. So the code is planned once more without a state, as if nothing were there yet: that
#      shows what the code says, and it is compared with the launch template that the servers really come from.
# Then the check is a visitor of the page, and takes one server away. The Auto Scaling group starts a new one, also
# when the check is killed meanwhile. And it takes the entries of servers that are gone out of the target groups. It changes nothing else of
# the learner's.
#
# The security groups and the routes are only read, "as written": the emulator's packet filter knows no load balancer (D86).
# What nobody answers is unknown, and nothing unknown passes. No line shows more of tofu's errors than their titles.
#
# What waits in the background, or in $(...), gives the check's lock (9) back: a check that is killed must not hold it.
# shellcheck disable=SC2016 # a $ in single quotes belongs to jq, or to the shell of the learner
# shellcheck source=/dev/null
source /opt/devlab/lib/check.sh
# shellcheck source=/dev/null
source /opt/devlab/lib/cloud.sh
cd / || exit 1

DIR=""

M_PLAN="in a copy of ~/shop-window, tofu plan says \"No changes\""
M_KNOWN="all parts of your network are in the state, none was made by hand"
M_SAME="new servers start with the image and the user data of your code"
M_PAGE="the load balancer answers from two servers in two zones, all of them with version v2"
M_HEAL="the check takes a server away: the page stays, and a new server answers within 90 seconds"
M_FRONT="visitors from the internet reach the load balancer, and it reaches the servers (as written)"
M_BACK="only the load balancer may go to the servers, and only on port 8080 (as written)"
KEEPS="A group keeps its rules when the last ingress or egress block is taken out of the code. Then write ingress = [] (or egress = []), or take the rule away: aws ec2 revoke-security-group-ingress (or -egress)."

# --- Asking ---

# go <command...>: in the background; `wait` afterwards. When the check is killed, it ends by itself: it only reads.
go() { "$@" 9>&- & }
# ask <file> <aws arguments...>: an answer of AWS, for `go`. <file>-rc is 0 when it came. 10 MB at most: it lies in the memory. The limit is
# in a shell of its own, or it would count for the whole check from then on.
ask() {
  local file=$DIR/$1
  shift
  (
    exec 9>&-
    ulimit -f 10240
    devlab_cloud_root "$@" --output json >"$file" 2>/dev/null
  ) && [ -s "$file" ]
  echo $? >"$file-rc"
}
# came <file...>: AWS has answered all of them.
came() {
  local file
  for file in "$@"; do [ "$(cat "$DIR/$file-rc" 2>/dev/null)" = 0 ] || return 1; done
}

# --- The learner's code ---

# code <file> <seconds> <command...>: in the copy, as `learner`, with these limits and settings (devlab_cloud_code).
# shellcheck disable=SC2034 # devlab_cloud_code gets their names
# The addresses: the plan needs only the emulator, and a check doesn't talk to a real cloud, whatever the code names as its endpoint.
LIMITS=(MemoryMax=1500M MemorySwapMax=0 IPAddressDeny=any IPAddressAllow=localhost "IPAddressAllow=$DEVLAB_CLOUD_SUBNET")
# shellcheck disable=SC2034
SETTINGS=(AWS_ENDPOINT_URL="$DEVLAB_CLOUD_URL" AWS_REGION="$DEVLAB_CLOUD_REGION" AWS_DEFAULT_REGION="$DEVLAB_CLOUD_REGION"
  AWS_EC2_METADATA_DISABLED=true)
code() { devlab_cloud_code "$DIR/$1" "$2" LIMITS SETTINGS "${@:3}"; }

# --- What there is ---

# Every program of `facts` begins with this. The lab's network is what the state says: each aws_vpc in it. The tutorial's has a state of
# its own, so it is never meant here.
FACTS='
def managed: $state[0] | .. | objects | select(.mode? == "managed");
def known: [managed | .values.id // empty];
def vpcs: [managed | select(.type == "aws_vpc") | .values.id];
def mine: IN(vpcs[]);
def subnets: [$subnets[0].Subnets[] | select(.VpcId | mine) | .SubnetId];
def tables: [$routes[0].RouteTables[] | select(.VpcId | mine)];
def balancers: [$balancers[0].LoadBalancers[] | select(.VpcId | mine)];
def asgs: [$asgs[0].AutoScalingGroups[] | select(any((.VPCZoneIdentifier // "") | split(",")[]; IN(subnets[])))];
def list: if type == "array" then . else [] end;
# When the emulator was stopped, the group has new servers afterwards, and its old ones stay there as "stopped", for good. Nobody made them by
# hand, and they serve nobody. Their tag says whose they were.
def left_over: .State.Name == "stopped" and (.InstanceId | IN(asgs[].Instances[].InstanceId) | not)
  and any(.Tags | list | .[]; .Key == "aws:autoscaling:groupName" and (.Value | IN(asgs[].AutoScalingGroupName)));
def machines: [$machines[0].Reservations[].Instances[] | select((.VpcId | mine) and (.State.Name | IN("pending", "running", "stopping", "stopped")))
  | select(left_over | not)];
def rules($ids; permissions): [$groups[0].SecurityGroups[] | select(.GroupId | IN($ids[])) | .GroupName as $group | (permissions | list)[] as $rule
  | ($rule | (.UserIdGroupPairs | list | map(.GroupId)) + (.IpRanges | list | map(.CidrIp)) + (.Ipv6Ranges | list | map(.CidrIpv6))
      + (.PrefixListIds | list | map(.PrefixListId)))[] as $source
  | {$group, $source, all: ($rule.IpProtocol == "-1"), protocol: $rule.IpProtocol, from: $rule.FromPort, to: $rule.ToPort}];
def opens($port): .all or (.protocol == "tcp" and .from <= $port and .to >= $port);
# Is it the template that a group uses? Code that names it only by its name leaves the id away, also in the answer of the emulator.
def used($uses; id; name): if $uses.LaunchTemplateId then id == $uses.LaunchTemplateId else name == $uses.LaunchTemplateName end;
def template($uses): [managed | select(.type == "aws_launch_template" and used($uses; .values.id; .values.name))][0];
# The groups whose code says nothing about one direction ("ingress" or "egress"): no block, and no rule as a resource of its own. OpenTofu
# keeps quiet then about a rule that is there all the same.
def silent($way): [managed | select(.type == "aws_security_group") | .address as $address | .values.id as $id
  | select(any($planned[0].resource_changes[]?; .address == $address and .change.after_unknown[$way] == true))
  | select(any(managed; .values.security_group_id? == $id
      and (.type == "aws_vpc_security_group_\($way)_rule" or (.type == "aws_security_group_rule" and .values.type == $way))) | not) | $id];
def by_hand($way; permissions): $groups[0].SecurityGroups[] | select(.GroupId | IN(silent($way)[])) | select(permissions | list | length > 0)
  | {what: "a rule (\($way)) of the security group \(.GroupName)"};
'
# facts <jq program>: over the state, the plan without a state, and the answers of AWS. Nothing when one of them is missing. The state is the
# learner's, so there is a limit for the time; after one program that needed too long, no other one starts. Not 0 when jq didn't finish.
facts() {
  local file rc
  local -a files=()
  [ ! -e "$DIR/slow" ] || return 1
  for file in state planned subnets routes gateways groups balancers targets asgs machines versions; do files+=(--slurpfile "$file" "$DIR/$file"); done
  timeout -k 5 20 jq -n -r "${files[@]}" "$FACTS $1" 2>/dev/null
  rc=$?
  case $rc in 124 | 137) : >"$DIR/slow" ;; esac
  return "$rc"
}

# settle: waits until every Auto Scaling group has the servers it wants (after a restart of the VM, or just after a change, that takes a
# moment), and then asks for everything.
quiet() {
  ask asgs autoscaling describe-auto-scaling-groups
  came asgs && (exec 9>&-; devlab_cloud_machines_ok 0) &&
    jq -e 'all(.AutoScalingGroups[]; (.Instances | length) == .DesiredCapacity and all(.Instances[]; .LifecycleState == "InService"))' "$DIR/asgs"
}
settle() {
  local by name number=0 i
  devlab_cloud_until 45 quiet
  go ask machines ec2 describe-instances
  go ask subnets ec2 describe-subnets
  go ask routes ec2 describe-route-tables
  go ask gateways ec2 describe-internet-gateways
  go ask groups ec2 describe-security-groups
  go ask balancers elbv2 describe-load-balancers
  go ask targets elbv2 describe-target-groups
  # Without a number AWS gives all versions of a template.
  while read -r by name; do
    number=$((number + 1))
    if [[ $name =~ ^[A-Za-z0-9][A-Za-z0-9()./_-]*$ ]]; then go ask "$number.template" ec2 describe-launch-template-versions "--launch-template-$by" "$name"; fi
  done < <(jq -r '[.AutoScalingGroups[].LaunchTemplate // empty
    | if .LaunchTemplateId then "id \(.LaunchTemplateId)" else "name \(.LaunchTemplateName)" end] | unique[]' "$DIR/asgs" 2>/dev/null)
  wait
  # Only whole answers. When one is missing, nothing is known about its template.
  : >"$DIR/versions"
  for ((i = 1; i <= number; i++)); do if came "$i.template"; then cat "$DIR/$i.template" >>"$DIR/versions"; fi; done
}

# --- Visitors ---

# visit: one request to the load balancer. STATUS is 000 when nobody answers within 2 seconds; VERSION and HOST are what the app says.
# Its name comes from the cloud, so nobody is asked where it is: with --resolve it is this VM, whatever the name says.
visit() {
  local text
  rm -f "$DIR/page"
  STATUS=$(
    exec 9>&-
    ulimit -f 100
    curl -q -g -s -m 2 --proto '=http' --noproxy '*' --resolve "$NAME:80:127.0.0.1" -o "$DIR/page" -w '%{http_code}' "http://$NAME/" 2>/dev/null
  )
  # The limit for the size ends curl before it can say anything.
  [ -n "$STATUS" ] || STATUS=long
  VERSION=- HOST=-
  text=$(head -c 200 "$DIR/page" 2>/dev/null | tr -d '\0')
  if [[ $text =~ ^Hello\ from\ go-hello\ ([A-Za-z0-9._-]+)\ on\ ([A-Za-z0-9._-]+)$ ]]; then
    VERSION=${BASH_REMATCH[1]} HOST=${BASH_REMATCH[2]}
  fi
}
# who <number> <id> <zone>: what this server calls itself, "-" when it doesn't say it. For `go`: many servers don't take longer than one.
who() {
  local host
  host=$(devlab_cloud_from "$2" hostname 5 2>/dev/null | head -c 200 | devlab_cloud_plain 100)
  echo "${host:--} $3 $2" >"$DIR/$1.host"
}
# round: who is there now ($DIR/hosts: "<hostname> <zone> <id>"), and what twelve visitors get ($DIR/answers: "<status> <version> <hostname>").
round() {
  local id zone number=0
  go ask machines ec2 describe-instances
  go ask asgs autoscaling describe-auto-scaling-groups
  wait
  came machines asgs || return 1
  rm -f "$DIR"/*.host
  facts 'machines[] | select(.State.Name == "running") | "\(.InstanceId) \(.Placement.AvailabilityZone)"' >"$DIR/running" || return 1
  while read -r id zone; do
    number=$((number + 1))
    go who "$number" "$id" "$zone"
  done < <(head -n 20 "$DIR/running")
  wait
  cat "$DIR"/*.host >"$DIR/hosts" 2>/dev/null
  : >"$DIR/answers"
  for _ in {1..12}; do visit; echo "$STATUS $VERSION $HOST" >>"$DIR/answers"; done
}
REFRESH="Did tofu apply end with an error about CancelInstanceRefresh? Then replace the servers by hand, as the README says under \"Good to know\"."
# page_why <answers> <hosts>: what is wrong with them; nothing when all is well.
page_why() {
  local wrong hosts zones
  wrong=$(awk '$1 != 200 { print $1; exit }' "$1")
  case "$wrong" in
    "") ;;
    000) echo "No answer from http://$NAME within 2 seconds. Does the load balancer have a listener on port 80?"; return ;;
    502) echo "The load balancer says 502: it has asked a server, and there was no answer. Does the app run there, and is 8080 the port of the target group? $REFRESH"; return ;;
    503) echo "The load balancer says 503: there is no server in its target group. Does the Auto Scaling group know the target group?"; return ;;
    long) echo "Something answers, but it isn't the app: its page is much too long."; return ;;
    504) echo "The load balancer says 504: a server took too long to answer."; return ;;
    *) echo "The load balancer answers with ${wrong}, and not with the page."; return ;;
  esac
  # Whose server is it? When only one load balancer has a listener on port 80, the emulator sends the visitors of all of them to it.
  wrong=$(answering "$1" "$2" | awk '$1 == "?" && $2 != "-" { print $2; exit }')
  if [ -n "$wrong" ]; then
    if grep -q '^- ' "$2"; then echo "$DEVLAB_CLOUD_BROKEN"; return; fi
    echo "A server answers (version $wrong) that isn't in the network of ~/shop-window. Has your load balancer a listener on port 80? And is the tea shop of the tutorial still running? Without a listener of yours, this emulator sends your visitors there."
    return
  fi
  wrong=$(awk '$2 != "v2" { print $2; exit }' "$1")
  case "$wrong" in
    "") ;;
    -) echo "Something answers, but it isn't the app with the version that start.sh gives it."; return ;;
    *) echo "Version $wrong still answers. A changed template counts only for new servers; the old ones stay as they are until somebody replaces them. Does the block instance_refresh do that in your code? It starts only when \"version\" itself changes: latest_version, not \"\$Latest\". $REFRESH"; return ;;
  esac
  hosts=$(awk '{ print $3 }' "$1" | sort -u | wc -l)
  if [ "$hosts" -lt 2 ]; then echo "All twelve answers came from the same server. There have to be two."; return; fi
  zones=$(answering "$1" "$2" | awk '{ print $3 }' | sort -u)
  if [ "$(wc -l <<<"$zones")" -lt 2 ]; then
    echo "All servers are in the same zone, $zones. If this data center has no power, the page is gone. If your Auto Scaling group has got its second subnet only now, or fewer servers than before: here, servers that run don't move. This replaces them: aws autoscaling start-instance-refresh --auto-scaling-group-name ..."
  fi
}
# answering <answers> <hosts>: who has given them: "<id> <version> <zone>", and "?" as the id of a server that isn't in the network.
answering() {
  awk 'FILENAME == ARGV[1] { zone[$1] = $2; id[$1] = $3; next }
    { print ($3 in id) ? id[$3] : "?", $2, zone[$3] }' "$2" "$1" | sort -u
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
devlab_cloud_code_back
DIR=$(devlab_cloud_temp folder) || exit 1
trap 'devlab_cloud_code_back; rm -rf "${DEVLAB_CLOUD_WORK:?}"' EXIT
trap 'exit 1' INT TERM HUP
echo '{}' >"$DIR/planned"

# --- The code: is it all built? ---

WHY="" STATE="" FRESH="" PENDING="" PLAN_WORKS=yes
if ! devlab_cloud_code_copy shop-window "$DIR/copy" LIMITS SETTINGS; then
  WHY="The check can't copy the folder ~/shop-window. Is it there, smaller than 20 MB, and no file in it bigger than 5 MB?"
elif [ ! -f "$DEVLAB_CLOUD_CODE/copy/terraform.tfstate" ]; then
  WHY="There is no terraform.tfstate in ~/shop-window, so nothing was built from there yet, or the state has another place (a backend in the code). In this folder: tofu init, tofu plan, tofu apply."
elif ! code init 20 bash -c 'tofu init -no-color -input=false >/dev/null && cat .terraform/terraform.tfstate'; then
  WHY=$(devlab_cloud_code_errors "$DIR/init")
  # For a module from the internet no answer comes (LIMITS), or an error about the module.
  if [[ $WHY == *odule* || $WHY == *"in time"* ]]; then
    WHY="${WHY%.}. Does the code use a module from the internet? The check doesn't load any: only modules in a folder inside ~/shop-window work."
  fi
  WHY="tofu init doesn't work in the copy. $WHY"
elif ! devlab_cloud_code_ours "$DIR/init"; then
  WHY="The code gives the state another place. In this lab it is the file terraform.tfstate in ~/shop-window, so take the backend out of the code."
else
  code plan 45 tofu plan -no-color -input=false -detailed-exitcode
  case $? in
    0) ;;
    2)
      PENDING=yes
      WHY=$(devlab_cloud_code_changes "$DIR/plan")
      WHY="tofu plan still wants to do something: ${WHY:-other outputs}. Either tofu apply is missing, or somebody has changed the cloud by hand."
      ;;
    *)
      PLAN_WORKS=""
      WHY="tofu plan doesn't work in the copy. $(devlab_cloud_code_errors "$DIR/plan")"
      ;;
  esac
  if code state 15 tofu show -json && timeout -k 5 20 jq -e .format_version "$DIR/state" >/dev/null 2>&1; then
    STATE=yes
    if code fresh 45 bash -c 'rm -f terraform.tfstate && exec tofu plan -no-color -input=false -out=devlab-check.plan' &&
      code planned 15 tofu show -json devlab-check.plan && timeout -k 5 20 jq -e .resource_changes "$DIR/planned" >/dev/null 2>&1; then
      FRESH=yes
    else
      echo '{}' >"$DIR/planned"
    fi
  fi
fi
devlab_cloud_line "$M_PLAN" "$WHY"
if [ -z "$STATE" ]; then
  devlab_cloud_later "everything else. First OpenTofu has to work with ~/shop-window: the check learns from its state which network is yours."
  devlab_cloud_end
fi
settle
if ! came subnets routes gateways groups balancers targets asgs machines; then
  devlab_cloud_line "$M_KNOWN" "$DEVLAB_CLOUD_BROKEN"
  devlab_cloud_later "everything else, for the same reason."
  devlab_cloud_end
fi

# --- Is it all in the code? ---

NETWORKS=$(facts 'vpcs | length')
if [ "$NETWORKS" = 0 ]; then
  devlab_cloud_line "$M_KNOWN" "There is no network in the state of ~/shop-window. It is the resource aws_vpc, and everything else is in it."
  devlab_cloud_later "everything else. First there has to be a network."
  devlab_cloud_end
fi
# "good", or what isn't in the state. Not counted is what AWS makes by itself: the group "default", the main route table, and the servers
# of an Auto Scaling group. This group, and the template that it uses, have to be there. What has no id at the end isn't in the state, either.
ANSWER=$(facts '
[ (subnets[] | {id: ., what: "the subnet \(.)"}),
  (tables[] | select(any(.Associations[]?; .Main) | not) | {id: .RouteTableId, what: "the route table \(.RouteTableId)"}),
  (tables[].Routes[].GatewayId // empty | select(startswith("igw-")) | {id: ., what: "the internet gateway \(.)"}),
  ($groups[0].SecurityGroups[] | select((.VpcId | mine) and .GroupName != "default") | {id: .GroupId, what: "the security group \(.GroupName)"}),
  (balancers[] | {id: .LoadBalancerArn, what: "the load balancer \(.LoadBalancerName)"}),
  ($targets[0].TargetGroups[] | select(.VpcId | mine) | {id: .TargetGroupArn, what: "the target group \(.TargetGroupName)"}),
  (asgs[] | {id: .AutoScalingGroupName, what: "the Auto Scaling group \(.AutoScalingGroupName)"}),
  (asgs[].LaunchTemplate // empty | {id: template(.).values.id, what: "the launch template \(.LaunchTemplateName // .LaunchTemplateId)"}),
  by_hand("ingress"; .IpPermissions), by_hand("egress"; .IpPermissionsEgress),
  (machines[] | select(.InstanceId | IN(asgs[].Instances[].InstanceId) | not) | {id: .InstanceId, what: "the server \(.InstanceId)"})
] | map(select(.id | IN(known[]) | not) | .what) | unique | if length == 0 then "good" else join(", ") end' | devlab_cloud_plain)
case "$ANSWER" in
  good) WHY="" ;;
  "") WHY=$DEVLAB_CLOUD_BROKEN ;;
  *) WHY="This is in your network, but not in the state: $ANSWER. Whoever builds the network again from the code won't have it. Write it in the code, and delete the one made by hand." ;;
esac
if [[ $ANSWER == *"a rule ("* ]]; then WHY+=" $KEEPS"; fi
# Why there is no plan without a state. When the plan with it didn't work either, that is one mistake, and it has its line already.
NOT_FRESH=""
if [ -z "$FRESH" ]; then
  if ! "$DEVLAB_CLOUD_ALIVE" 2>/dev/null; then
    NOT_FRESH=$DEVLAB_CLOUD_BROKEN
  elif [ -z "$PLAN_WORKS" ]; then
    NOT_FRESH="First tofu plan has to work."
  else
    NOT_FRESH="The check has planned your code as if nothing were there yet, and that doesn't work. $(devlab_cloud_code_errors "$DIR/fresh")"
  fi
fi
if [ -z "$WHY$FRESH" ]; then
  devlab_cloud_later "whether rules of your security groups were made by hand. $NOT_FRESH"
else
  devlab_cloud_line "$M_KNOWN" "$WHY"
fi

# For each Auto Scaling group the version of the template that it uses, against the code: "good", "none" (no group), "bare <group>" (a
# group without a template), "hand" (a template that isn't in the state), "unknown", "old <used> <newest>" or "other <address>".
ANSWER=$(facts '
asgs as $all
| if ($all | length) == 0 then "none" else
  [$all[] | .AutoScalingGroupName as $name | .LaunchTemplate as $uses
    | if $uses == null then "bare \($name)" else
        [$versions[].LaunchTemplateVersions[] | select(used($uses; .LaunchTemplateId; .LaunchTemplateName))] as $versions
        | ($versions | map(.VersionNumber) | max) as $newest
        | ($uses.Version // "$Default") as $word
        | (if $word == "$Latest" then $newest elif $word == "$Default" then ($versions[] | select(.DefaultVersion) | .VersionNumber)
            else ($word | tonumber) end) as $used
        | ($versions[] | select(.VersionNumber == $used) | .LaunchTemplateData) as $real
        | template($uses).address as $address
        | [$planned[0].resource_changes[]? | select(.address == $address) | .change][0] as $code
        | if $address == null then "hand"
          elif $code.after_unknown.user_data == true or $code.after_unknown.image_id == true then "unknown"
          elif $code.after.image_id == $real.ImageId and ($code.after.user_data // "") == ($real.UserData // "") then "good"
          elif $used != $newest then "old \($used) \($newest)"
          else "other \($address)" end
      end]
  | if length != ($all | length) then error("something is missing") else (map(select(. != "good"))[0] // "good") end
end' | devlab_cloud_plain)
case "$ANSWER" in
  none) devlab_cloud_later "how new servers start. There is no Auto Scaling group in your network." ;;
  hand) devlab_cloud_later "whether new servers start as the code says. The launch template has to be in the code first." ;;
  bare\ *) devlab_cloud_line "$M_SAME" "The Auto Scaling group ${ANSWER#bare } has no launch template of its own (launch_template)." ;;
  "") devlab_cloud_line "$M_SAME" "$DEVLAB_CLOUD_BROKEN" ;;
  *)
    if [ -n "$NOT_FRESH" ]; then
      WHY=$NOT_FRESH
    else
      case "$ANSWER" in
        good) WHY="" ;;
        unknown) WHY="In the launch template the image or the user data has something in it that is known only after tofu apply, an id for example. So nobody can compare it. Write names there, no ids." ;;
        old\ *)
          read -r _ USED NEWEST <<<"$ANSWER"
          WHY="The Auto Scaling group still uses version $USED of the launch template, and the newest is $NEWEST. Which version does the code give the group? And is there an ignore_changes that hides it?"
          ;;
        *) WHY="The real launch template isn't as the code says (${ANSWER#other }), and the plan doesn't show it. Is there an ignore_changes in the code?" ;;
      esac
      # Without a plan nobody knows whether it would show the difference.
      if [ -n "$WHY" ] && { [ -n "$PENDING" ] || [ -z "$PLAN_WORKS" ]; }; then WHY="The launch template that the servers come from isn't as the code says yet. First tofu plan has to be empty."; fi
    fi
    if [ -n "$NOT_FRESH" ] && [ -z "$PLAN_WORKS" ]; then
      devlab_cloud_later "whether new servers start as the code says. $NOT_FRESH"
    else
      devlab_cloud_line "$M_SAME" "$WHY"
    fi
    ;;
esac

# --- The page ---

COUNT=$(facts 'balancers | length')
NAME=$(facts 'balancers[0].DNSName // empty')
KIND=$(facts 'balancers[0].Type // empty' | devlab_cloud_plain 40)
SERVING=""
if [ -z "$COUNT" ]; then
  devlab_cloud_line "$M_PAGE" "$DEVLAB_CLOUD_BROKEN"
elif [ "$COUNT" != 1 ]; then
  if [ "$COUNT" = 0 ]; then WHY="There is no load balancer in your network yet."; else WHY="There are $COUNT load balancers in your network. Which one is for the visitors? One is enough."; fi
  devlab_cloud_line "$M_PAGE" "$WHY"
elif [ -z "$KIND" ]; then
  devlab_cloud_line "$M_PAGE" "$DEVLAB_CLOUD_BROKEN"
elif [ "$KIND" != application ]; then
  devlab_cloud_line "$M_PAGE" "Your load balancer has the type $KIND, and the task asks for an Application Load Balancer: load_balancer_type = \"application\", or no such line at all. It understands HTTP, the others only pass connections on."
elif [[ ! $NAME =~ ^[A-Za-z0-9][A-Za-z0-9.-]*\.localhost\.floci\.io$ ]]; then
  # curl takes a number as an address, and a "-" in front as something else, in spite of --resolve.
  devlab_cloud_line "$M_PAGE" "$DEVLAB_CLOUD_BROKEN"
else
  # A server that is new needs a moment until it gets visitors.
  UNTIL=$(($(devlab_cloud_uptime) + 30))
  while :; do
    if round; then WHY=$(page_why "$DIR/answers" "$DIR/hosts"); else WHY=$DEVLAB_CLOUD_BROKEN; fi
    if [ -z "$WHY" ] || [ "$(devlab_cloud_uptime)" -ge "$UNTIL" ]; then break; fi
    sleep 1
  done
  devlab_cloud_line "$M_PAGE" "$WHY"
  [ -n "$WHY" ] || SERVING=yes
fi

# --- One server less ---

# forget: after a server was taken away. Until the entries of all servers that are gone are out (0 in the file `forgotten`), an answer of a new
# server says nothing: it can come through an entry that was made by hand for an old one. The file with the servers from before is a copy,
# because the check asks for them again later.
forget() {
  devlab_cloud_forget_targets "$VICTIM" "$DIR/machines-before"
  echo $? >"$DIR/forgetting"
  mv "$DIR/forgetting" "$DIR/forgotten"
}

# Every server that answers has to be in a group. One that nobody would bring back isn't taken away.
VICTIM="" ALONE="" GROUPED=yes
if [ -n "$SERVING" ]; then
  facts 'asgs[].Instances[].InstanceId' >"$DIR/grouped" || GROUPED=""
  answering "$DIR/answers" "$DIR/hosts" | cut -d ' ' -f 1 >"$DIR/serving"
  read -r VICTIM <"$DIR/serving"
  ALONE=$(grep -vxFf "$DIR/grouped" "$DIR/serving" | head -n 1)
fi
if [ -z "$SERVING" ]; then
  devlab_cloud_later "what happens when a server is lost. First the page has to come from two servers."
elif [ -z "$GROUPED" ]; then
  devlab_cloud_line "$M_HEAL" "$DEVLAB_CLOUD_BROKEN"
elif [ -n "$ALONE" ]; then
  devlab_cloud_line "$M_HEAL" "The server $ALONE belongs to no Auto Scaling group, so nobody would bring it back when it is lost. (The check has taken none away.)"
elif ask loss ec2 terminate-instances --instance-ids "$VICTIM"; ! came loss; then
  devlab_cloud_line "$M_HEAL" "$DEVLAB_CLOUD_BROKEN"
else
  STARTED=$(devlab_cloud_uptime)
  ALL=0 GOOD=0 NEW="" TOOK=0 CAME=0 READY=""
  cp "$DIR/machines" "$DIR/machines-before"
  go forget >/dev/null 2>&1
  while [ "$TOOK" -lt 90 ]; do
    [ "$(cat "$DIR/forgotten" 2>/dev/null)" != 0 ] || READY=yes
    visit
    ALL=$((ALL + 1))
    if [ "$STATUS" = 200 ]; then
      GOOD=$((GOOD + 1))
      if [ -z "$NEW" ] && [ -n "$READY" ] && [ "$HOST" != - ] && ! grep -q "^$HOST " "$DIR/hosts"; then NEW=$VERSION CAME=$TOOK; fi
    fi
    TOOK=$(($(devlab_cloud_uptime) - STARTED))
    # Some more after the new one, so that a single lost request doesn't decide.
    if [ -n "$NEW" ] && [ "$ALL" -ge 100 ]; then break; fi
    sleep 0.1
  done
  if [ -z "$READY" ]; then
    WHY=$DEVLAB_CLOUD_BROKEN
  elif [ -z "$NEW" ]; then
    WHY="After 90 seconds no new server answers. What does the group say? aws autoscaling describe-scaling-activities. And does a new server get into the target group?"
  elif [ "$NEW" != v2 ]; then
    WHY="The new server answers with version $NEW."
  elif [ $((GOOD * 10)) -lt $((ALL * 9)) ]; then
    WHY="Only $GOOD of $ALL requests got the page meanwhile. At least 9 of 10 have to."
  else
    WHY=""
  fi
  devlab_cloud_line "$M_HEAL" "$WHY"
  [ -n "$WHY" ] || info "The new server came after about $CAME seconds, and $GOOD of $ALL requests got the page meanwhile."
  # The last line looks at the groups of the new server, too: the template could give it others. An emulator that has stopped answering
  # meanwhile isn't asked: that could take longer than the check may. Without an answer that line says that the test didn't work.
  if ! { "$DEVLAB_CLOUD_ALIVE" 2>/dev/null && ask machines ec2 describe-instances && came machines; }; then : >"$DIR/machines"; fi
fi

# --- Who may go where, as written ---

if [ "$COUNT" != 1 ] || [ "$KIND" != application ]; then
  devlab_cloud_later "who may go where. First there has to be one Application Load Balancer."
  devlab_cloud_end
fi
# "good", "internal", "road <subnet>" (no way to the internet from there), "door <gateway>" (the way leads to a gateway that isn't attached to
# this network; the emulator doesn't look), "closed" (port 80), or "silent" (no rule for what goes out).
ANSWER=$(facts '
balancers[0] as $balancer
| def table($subnet): (map(select(any(.Associations[]?; .SubnetId == $subnet)))
    + map(select(.VpcId == $balancer.VpcId and any(.Associations[]?; .Main))))[0];
  [$balancer.AvailabilityZones[].SubnetId | . as $subnet
    | {$subnet, doors: [tables | table($subnet).Routes[] | select(.DestinationCidrBlock == "0.0.0.0/0") | .GatewayId // empty | select(startswith("igw-"))]}] as $ways
| [$gateways[0].InternetGateways[] | select(any((.Attachments | list)[]; .VpcId == $balancer.VpcId)) | .InternetGatewayId] as $attached
| [$ways[] | select(.doors == []) | .subnet] as $lost
| [$ways[] | select(any(.doors[]; IN($attached[])) | not) | .doors[0]] as $nowhere
| if $balancer.Scheme != "internet-facing" then "internal"
  elif ($lost | length) > 0 then "road \($lost[0])"
  elif ($nowhere | length) > 0 then "door \($nowhere[0])"
  elif any(rules($balancer.SecurityGroups; .IpPermissions)[]; .source == "0.0.0.0/0" and opens(80)) | not then "closed"
  elif any(rules($balancer.SecurityGroups; .IpPermissionsEgress)[]; opens(8080)) | not then "silent"
  else "good" end' | devlab_cloud_plain)
case "$ANSWER" in
  good) WHY="" ;;
  internal) WHY="The load balancer is an internal one (internal = true), so on the real AWS nobody on the internet reaches it." ;;
  road\ *) WHY="The load balancer is in the subnet ${ANSWER#road }, and there is no way from there to the internet: its route table needs a route for 0.0.0.0/0 to an internet gateway. This emulator doesn't miss it, the real AWS does." ;;
  door\ *) WHY="The route for 0.0.0.0/0 leads to the internet gateway ${ANSWER#door }, and that one isn't attached to your network. Does your aws_internet_gateway have the right vpc_id? This emulator doesn't look, the real AWS refuses such a route." ;;
  closed) WHY="No rule in the load balancer's security group lets everybody (0.0.0.0/0) in on port 80." ;;
  silent) WHY="The load balancer's security group has no rule that lets it out to port 8080, so on the real AWS it can't reach the servers. OpenTofu takes away the rule \"everything may go out\" that AWS gives a new group. If you want it, write it in the code (egress)." ;;
  *) WHY=$DEVLAB_CLOUD_BROKEN ;;
esac
devlab_cloud_line "$M_FRONT" "$WHY"

# "good", "none" (no servers), "default" (one is in the group that AWS makes by itself: everything in it may go to everything else in it, on
# AWS; the emulator shows no rule for that), "foreign <rule>": the first one that isn't exactly tcp 8080 from a group of the load balancer, or
# "closed <server>": none of its groups has that rule. A server with a group that nobody knows is unknown.
ANSWER=$(facts '
balancers[0].SecurityGroups as $front
| ($groups[0].SecurityGroups | map({(.GroupId): .GroupName}) | add) as $names
| def right: (.source | IN($front[])) and .protocol == "tcp" and .from == 8080 and .to == 8080;
  [machines[] | {id: .InstanceId, groups: [.SecurityGroups[].GroupId]}] as $servers
| [$servers[].groups[]] as $web
| if any($web[]; $names[.] == null) then error("a group is missing") else . end
| if ($servers | length) == 0 then "none"
  elif any($web[]; $names[.] == "default") then "default"
  else first(rules($web; .IpPermissions)[] | select(right | not)
      | "foreign " + (if .all then "everything" else "\(.protocol) \([.from, .to] | unique | map(tostring) | join("-"))" end)
        + " from " + (if $names[.source] then "the group " + $names[.source] else .source end) + " (in the group " + .group + ")")
    // first($servers[] | select(any(rules(.groups; .IpPermissions)[]; right) | not) | "closed " + .id)
    // "good" end' | devlab_cloud_plain)
case "$ANSWER" in
  good) devlab_cloud_line "$M_BACK" "" ;;
  none) devlab_cloud_later "who may go to the servers. First there have to be some." ;;
  default) devlab_cloud_line "$M_BACK" "A server is in the group default. On the real AWS everything in that group may go to everything else in it, so more than the load balancer gets in. Give the servers only groups of your own: vpc_security_group_ids in the launch template." ;;
  closed\ *) devlab_cloud_line "$M_BACK" "No security group of the server ${ANSWER#closed } lets the load balancer in on port 8080. On the real AWS no visitor would get the page from it. A new server gets the groups that the launch template names." ;;
  foreign\ *) devlab_cloud_line "$M_BACK" "A rule lets in more than it should: ${ANSWER#foreign }. The only source has to be the security group of the load balancer, and the only port 8080 (tcp). You don't find it in your code? $KEEPS" ;;
  *) devlab_cloud_line "$M_BACK" "$DEVLAB_CLOUD_BROKEN" ;;
esac

devlab_cloud_end
