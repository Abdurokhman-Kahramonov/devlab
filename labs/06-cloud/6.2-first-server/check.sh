#!/usr/bin/env bash
# Lab 6.2 check. Two servers are tried: the learner's `web-1`, and a new one that the check starts from the template `web`,
# without a hand (D90). The connections come from this VM and from inside `office` and `visitor`.
#
# The filter drops what no rule allows, so nothing comes back ("silent"). A port that a rule opens answers, or refuses at once
# when no program listens. "Silent" counts only when, from the same place and at the same moment, port 8080 of the same
# server is open. What nobody can try, every port and every source, is read in the rules of the servers' groups.
# That an address belongs to the server that is meant: Docker says so (devlab_cloud_machines_ok), and the app has to say the
# same there as inside the server. What nobody answers is unknown, and nothing unknown passes.
#
# What waits in the background, or in $(...), gives the check's lock (9) back: a check that is killed must not hold it.
#
# The learner's private key is copied into the check's folder, for root only, and never printed.
# shellcheck source=/dev/null
source /opt/devlab/lib/check.sh
# shellcheck source=/dev/null
source /opt/devlab/lib/cloud.sh
cd / || exit 1

STATE=/var/lib/devlab/6.2-first-server
KEY_FILE=/home/learner/.ssh/web-key
DIR=""
UNTESTED=""

# --- Lines ---

# line <message> <reason, or "" when all is well>: PASS, or FAIL and why.
line() {
  if [ -z "$2" ]; then check "$1" true; else check "$1" false; info "$2"; fi
}
# A line that is left out. The end of the check doesn't let the lab pass with one.
later() { UNTESTED=yes; info "Not tested yet: $1"; }
end() {
  if [ -n "$UNTESTED" ] && [ "$DEVLAB_FAILED" = 0 ]; then
    check "everything could be tested" false
    info "Something above wasn't tested. Check again in a moment. If it stays like this, click Reset."
  fi
  finish
}
BROKEN="The test itself didn't work: the emulator doesn't answer as it should. Check again in a moment. If it stays like this, click Reset."

# --- Trying ---

# What a server is asked from one place: port 22, port 8080, and one that nobody has opened.
# probe <file> <from: an instance id, or "here"> <address>: "<port> <open|refused|silent>" per line.
probe() {
  local file=$DIR/$1 from=$2 address=$3 script
  # shellcheck disable=SC2016 # the shell that runs it reads them
  script='for port in 22 8080 '$OTHER_PORT'; do
    { timeout 3 bash -c "exec 3<>/dev/tcp/'$address'/$port" 2>/dev/null
      case $? in 0) echo "$port open" ;; 1) echo "$port refused" ;; 124) echo "$port silent" ;; esac; } &
  done; wait'
  (
    exec 9>&-
    if [ "$from" = here ]; then
      bash -c "$script" </dev/null
    else
      devlab_cloud_from "$from" "$script" 10
    fi 2>/dev/null | head -c 200 >"$file"
  ) &
}
# got <file> <port>: what probe has found; empty when nobody knows.
got() { sed -n "s/^$2 //p" "$DIR/$1" 2>/dev/null; }

# login <file> <address>: does the learner's key open the server, coming from `office`? 0 or not, in the file.
login() {
  (
    exec 9>&-
    timeout -k 5 25 ssh -n -F /dev/null -i "$DIR/key" -o IdentitiesOnly=yes -o BatchMode=yes -o LogLevel=ERROR -o ConnectTimeout=8 \
      -o StrictHostKeyChecking=no -o UserKnownHostsFile=/dev/null -o GlobalKnownHostsFile=/dev/null \
      -o ProxyCommand="timeout -k 5 15 docker exec -i floci-aws-ec2-$OFFICE socat - TCP:$2:22,connect-timeout=5" \
      root@server true >/dev/null 2>&1
    echo $? >"$DIR/$1"
  ) &
}

# ask <file> <aws arguments...>: a list of AWS, in the background; empty when nobody answers.
ask() {
  local file=$DIR/$1
  shift
  (
    exec 9>&-
    devlab_cloud_root "$@" --output json >"$file" 2>"$file-error"
  ) &
}

# The first line of what an app says: a server is the learner's, so not more than that, and no control characters.
one_line() { head -c 300 | LC_ALL=C tr -cd ' -~\n' | sed -n 1p; }
# says <instance id>: what the app answers inside the server.
says() { devlab_cloud_from "$1" 'curl -s -m 3 http://localhost:8080/ | head -c 300' 10 2>/dev/null | one_line; }
# says_at <file> <address>: what it answers to this VM, at the server's public address.
says_at() {
  (
    exec 9>&-
    curl -q -s -m 5 --noproxy '*' "http://$2:8080/" 2>/dev/null | one_line >"$DIR/$1"
  ) &
}
# answer <instance id> <until, in seconds since the boot>: the same as says, but waits until the app has started. Its word
# doesn't change any more then.
answer() {
  local text
  while text=$(says "$1"); [ -z "$text" ] && [ "$(devlab_cloud_uptime)" -lt "$2" ]; do sleep 0.3; done
  printf '%s\n' "$text"
}
# address <instance id> <until>: the server's public address; "none" when it runs and AWS names none, several times; empty
# when nobody knows.
address() {
  local state address none=0
  while :; do
    read -r state address < <(devlab_cloud_root ec2 describe-instances --instance-ids "$1" \
      --query 'Reservations[0].Instances[0].[State.Name,PublicIpAddress]' --output text 2>/dev/null)
    if devlab_cloud_ours "$address"; then
      echo "$address"
      return
    fi
    if [ "$state $address" = "running None" ]; then none=$((none + 1)); else none=0; fi
    if [ "$none" = 4 ]; then
      echo none
      return
    fi
    [ "$(devlab_cloud_uptime)" -lt "$2" ] || return
    sleep 0.3
  done
}

# of <file> <jq arguments...>: a value from one of the lists below.
of() { jq -r "${@:2}" "$DIR/$1" 2>/dev/null; }
# plain: only what a name, an address or an id has, on one line.
plain() { tr -cd 'A-Za-z0-9:/_+=,.@* ()-' | cut -c 1-"${1:-300}"; }

cleanup() {
  wait
  devlab_cloud_check_back ec2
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
if ! cleanup; then
  check "an earlier, interrupted check is cleaned up" false
  info "The emulator didn't answer. Check again in a moment."
  finish
fi
DIR=$(devlab_cloud_temp folder) || exit 1
trap 'cleanup || info "The check could not remove the server it has started. The next check does it first."; rm -rf "${DEVLAB_CLOUD_WORK:?}"' EXIT
trap 'exit 1' INT TERM HUP

WORD=$(cat "$STATE/word" 2>/dev/null)
OFFICE=$(cat "$STATE/office" 2>/dev/null)
VISITOR=$(cat "$STATE/visitor" 2>/dev/null)
OFFICE_GROUP=$(cat "$STATE/office-group" 2>/dev/null)
OTHER_PORT=$((RANDOM % 20000 + 20000))
# After a restart of the VM the servers need a moment.
MACHINES=yes
devlab_cloud_until 40 devlab_cloud_machines_ok 2 || MACHINES=no
A_OFFICE="" A_VISITOR=""
if [ -n "$WORD" ] && [ -n "$OFFICE" ] && [ -n "$VISITOR" ]; then
  A_OFFICE=$(devlab_cloud_address "$OFFICE")
  A_VISITOR=$(devlab_cloud_address "$VISITOR")
fi
if [ -z "$A_OFFICE" ] || [ -z "$A_VISITOR" ] || ! devlab_cloud_from "$OFFICE" true >/dev/null 2>&1 ||
  ! devlab_cloud_from "$VISITOR" true >/dev/null 2>&1; then
  check "the servers office and visitor run" false
  info "One of them is gone or stopped, and the check needs both. Start it again (aws ec2 start-instances), or click Reset."
  finish
fi
if [ "$MACHINES" = no ]; then
  check "every server is where AWS says" false
  info "The test itself didn't work: a server that should run doesn't, or it has another address. That can happen just after a restart. Check again in a moment. If it stays like this, click Reset."
  finish
fi

# --- What is there ---

ask versions ec2 describe-launch-template-versions --launch-template-name web
# The check's own servers aren't meant: the template may give them the name, too.
named() {
  devlab_cloud_root ec2 describe-instances --filters Name=tag:Name,Values=web-1 \
    Name=instance-state-name,Values=pending,running,stopping,stopped --output json 2>/dev/null |
    jq '[.Reservations[].Instances[] | select((.Tags // []) | any(.Key == "devlab-check") | not)]' >"$DIR/named" 2>/dev/null
  # One that is just starting: once more.
  ! grep -q '"Name": "pending"' "$DIR/named"
}
devlab_cloud_until 15 named
wait
# For a template that isn't there AWS has an error, and the emulator an empty list.
case "$(of versions '.LaunchTemplateVersions | length')" in
  "") if [[ "$(devlab_cloud_error "$DIR/versions-error")" == InvalidLaunchTemplate* ]]; then TEMPLATE=no; else TEMPLATE=unknown; fi ;;
  0) TEMPLATE=no ;;
  *) TEMPLATE=yes ;;
esac
DEFAULT=$(of versions '.LaunchTemplateVersions[] | select(.DefaultVersion) | .VersionNumber')
NEWEST=$(of versions '[.LaunchTemplateVersions[].VersionNumber] | max')
# default_of <path>: a value of the template's default version, cleaned.
default_of() { of versions ".LaunchTemplateVersions[] | select(.DefaultVersion) | .LaunchTemplateData | $1 // empty" | plain 100; }

# --- The lines ---

M_WEB="the server web-1 runs, and its app says the right word"
M_NEW="a new server from the template web says it too, without a hand"
M_ALL="everybody can reach the app on port 8080"
M_SSH="from office, your key ~/.ssh/web-key opens SSH"
M_VISITOR="from visitor, SSH is closed"
M_REST="nothing else is open: port 8080 for everybody, port 22 for office"
M_SECRET="no key and no password is in the user data"

# The new server first: while it starts, web-1 is looked at.
WEB="" NEW="" A_WEB="" A_NEW="" IN_WEB="" IN_NEW="" NEW_ERROR=""
IMAGE=$(default_of .ImageId)
if [ "$TEMPLATE" = yes ] && [ "$IMAGE" = "$DEVLAB_CLOUD_AMI" ]; then
  # No version is asked for, so AWS takes the default one, as for everybody who doesn't say more.
  NEW=$(devlab_cloud_root ec2 run-instances --launch-template LaunchTemplateName=web --count 1 --tag-specifications \
    'ResourceType=instance,Tags=[{Key=devlab-check,Value=yes}]' 'ResourceType=volume,Tags=[{Key=devlab-check,Value=yes}]' \
    --query 'Instances[0].InstanceId' --output text 2>"$DIR/new-error")
  if [[ ! $NEW =~ ^i-[0-9a-f]+$ ]]; then
    NEW=""
    NEW_ERROR=$(devlab_cloud_error "$DIR/new-error")
  fi
fi
STARTED=$(devlab_cloud_uptime)

# --- web-1 ---

COUNT=$(of named length)
RUNNING=$(of named '[.[] | select(.State.Name == "running")] | length')
if [ -z "$COUNT" ] || [ -z "$RUNNING" ]; then
  line "$M_WEB" "$BROKEN"
elif [ "$COUNT" = 0 ]; then
  line "$M_WEB" "There is no server with the name web-1. The name is the tag Name: aws ec2 run-instances … --tag-specifications 'ResourceType=instance,Tags=[{Key=Name,Value=web-1}]'"
elif [ "$RUNNING" = 0 ]; then
  line "$M_WEB" "web-1 doesn't run, its state is \"$(of named '.[0].State.Name' | plain 20)\". Is it stopped? aws ec2 start-instances --instance-ids …"
elif [ "$RUNNING" -gt 1 ]; then
  line "$M_WEB" "$RUNNING running servers have the name web-1, so nobody knows which one you mean. Terminate the old ones: aws ec2 terminate-instances --instance-ids …"
else
  WEB=$(of named '.[] | select(.State.Name == "running") | .InstanceId')
  A_WEB=$(exec 9>&-; address "$WEB" $((STARTED + 15)))
  if [ -z "$A_WEB" ]; then
    line "$M_WEB" "$BROKEN"
  elif [ "$A_WEB" = none ]; then
    A_WEB=""
    line "$M_WEB" "web-1 has no public address, so nobody can reach it. Terminate it, and start a new one from the template."
  else
    # Just after a restart its app may need a moment, too.
    IN_WEB=$(exec 9>&-; answer "$WEB" $((STARTED + 40)))
    if [[ $IN_WEB == *" $WORD "* ]]; then
      line "$M_WEB" ""
    elif [ -n "$IN_WEB" ]; then
      line "$M_WEB" "Something answers inside web-1 on port 8080, but without the word of APP_VERSION from ~/old-server/start.sh."
    elif [ "$(exec 9>&-; devlab_cloud_from "$WEB" 'test -e /var/log/cloud-init-output.log || echo none' 10 2>/dev/null | one_line)" = none ]; then
      # Also when Docker or the VM stopped in the first second of the server: the emulator doesn't make up for it.
      line "$M_WEB" "Inside web-1 nothing answers on port 8080, and its log /var/log/cloud-init-output.log isn't there: no user data has run in it. Did it get none, or none that starts with \"#!\"? Or was the VM stopped just as web-1 started? Terminate it, and start a new one from the template."
    else
      line "$M_WEB" "Inside web-1 nothing answers on port 8080. Its log is /var/log/cloud-init-output.log. If it has worked before a restart: user data runs only once, and later only what is in /etc/rc.local."
    fi
  fi
fi

# --- A new server from the template ---

if [ "$TEMPLATE" = unknown ]; then
  line "$M_NEW" "$BROKEN"
elif [ "$TEMPLATE" = no ]; then
  line "$M_NEW" "There is no launch template with the name web: aws ec2 create-launch-template"
elif [ "$IMAGE" != "$DEVLAB_CLOUD_AMI" ]; then
  line "$M_NEW" "The template (version $DEFAULT, its default) has the image \"$IMAGE\". It has to be $DEVLAB_CLOUD_AMI."
elif [ -z "$NEW" ] && [ -z "$NEW_ERROR" ]; then
  line "$M_NEW" "$BROKEN"
elif [ -z "$NEW" ]; then
  line "$M_NEW" "AWS starts no server from the template: $NEW_ERROR. Try it: aws ec2 run-instances --launch-template LaunchTemplateName=web"
else
  A_NEW=$(exec 9>&-; address "$NEW" $((STARTED + 60)))
  if [ -z "$A_NEW" ]; then
    line "$M_NEW" "$BROKEN"
  elif [ "$A_NEW" = none ]; then
    A_NEW=""
    line "$M_NEW" "A new server from the template has no public address, so nobody can reach it. Does the template say \"AssociatePublicIpAddress\": false?"
  else
    IN_NEW=$(exec 9>&-; answer "$NEW" $((STARTED + 45)))
    if [[ $IN_NEW == *" $WORD "* ]]; then
      line "$M_NEW" ""
    elif [ "$DEFAULT" != "$NEWEST" ]; then
      line "$M_NEW" "Version $DEFAULT is the template's default, and a server from it doesn't say the word. The newest version is $NEWEST: aws ec2 modify-launch-template --launch-template-name web --default-version $NEWEST"
    elif [ -n "$IN_NEW" ]; then
      line "$M_NEW" "A new server answers, but without the word of APP_VERSION from ~/old-server/start.sh."
    elif [ -z "$(default_of .UserData)" ]; then
      line "$M_NEW" "Inside a new server nothing answers on port 8080: the template has no user data (UserData)."
    elif [ "$(of versions '.LaunchTemplateVersions[] | select(.DefaultVersion) | .LaunchTemplateData.UserData' | base64 -d 2>/dev/null | tr -d '\0' | head -c 2)" != '#!' ]; then
      line "$M_NEW" "Inside a new server nothing answers on port 8080. The user data in the template doesn't start with \"#!\", so the server doesn't take it for a script."
    else
      line "$M_NEW" "Inside a new server nothing answers on port 8080. What you have done by hand in web-1 isn't in the template. Start one yourself and look into its /var/log/cloud-init-output.log."
    fi
  fi
fi

# --- Who reaches what ---

title() { if [ "$1" = new ]; then echo "a new server from the template"; else echo "$1"; fi; }
SERVERS=()
declare -A INSIDE=([web-1]=$IN_WEB [new]=$IN_NEW)
for server in "web-1 $WEB $A_WEB" "new $NEW $A_NEW"; do
  read -r name id address <<<"$server"
  if [ -n "$address" ]; then
    SERVERS+=("$server")
  elif [ -n "$id" ]; then
    later "who reaches $(title "$name"). First it needs an address."
  fi
done

if [ "${#SERVERS[@]}" = 0 ]; then
  later "who reaches your servers. First one has to run."
else
  devlab_cloud_learner head -c 4096 "$KEY_FILE" >"$DIR/key.txt"
  KEY_MODE=$(devlab_cloud_learner stat -L -c %a "$KEY_FILE" | plain 4)
  # A private key has to end with a newline.
  (umask 077 && { cat "$DIR/key.txt"; echo; } >"$DIR/key")
  # The new server's sshd may need a moment.
  for server in "${SERVERS[@]}"; do
    read -r _ id _ <<<"$server"
    devlab_cloud_until 15 devlab_cloud_from "$id" 'ss -Hltn "sport = :22" | grep -q .' >/dev/null 2>&1
  done
  for server in "${SERVERS[@]}"; do
    read -r name _ address <<<"$server"
    probe "$name-here" here "$address"
    probe "$name-office" "$OFFICE" "$address"
    probe "$name-visitor" "$VISITOR" "$address"
    says_at "$name-said" "$address"
    [ ! -s "$DIR/key.txt" ] || login "$name-login" "$address"
  done
  # The control of D86: the group of `visitor` lets in this VM and nobody else. If `office` gets there, nothing filters.
  probe control-here here "$A_VISITOR"
  probe control-office "$OFFICE" "$A_VISITOR"
  ask groups ec2 describe-security-groups
  ask servers ec2 describe-instances --instance-ids "$OFFICE" "$VISITOR" ${WEB:+"$WEB"} ${NEW:+"$NEW"}
  ask pairs ec2 describe-key-pairs
  wait

  # server_has <instance id> <jq path>: a value of this server.
  # shellcheck disable=SC2016 # jq's variable
  server_has() { of servers --arg id "$1" '.Reservations[].Instances[] | select(.InstanceId == $id) | '"$2"' // empty' | plain 200; }
  group_names() { server_has "$1" '([.SecurityGroups[].GroupName] | join(", "))'; }
  OFFICE_PRIVATE=$(server_has "$OFFICE" .PrivateIpAddress)

  # The groups of a server. Without each of them in the list, and without the server, nobody knows its rules: an error.
  # shellcheck disable=SC2016 # jq's variables
  MINE='
def list: if type == "array" then . else [] end;
($servers[0].Reservations | map(.Instances[]) | map(select(.InstanceId == $id)) | .[0].SecurityGroups | map(.GroupId)) as $mine
| ($groups[0].SecurityGroups | map({(.GroupId): .GroupName}) | add) as $names
| if ($mine | length) == 0 or any($mine[]; $names[.] == null) then error("a group is missing") else . end
| $groups[0].SecurityGroups[] | select(.GroupId | IN($mine[]))'
  # Every rule of them, but the two that the task wants: "tcp 22 from 172.31.0.0/16 (in the group web)".
  # shellcheck disable=SC2016 # jq's variables
  FOREIGN=$MINE'
| .GroupName as $group | .IpPermissions[]
| . as $rule
| ((.UserIdGroupPairs | list | map(.GroupId)) + (.IpRanges | list | map(.CidrIp)) + (.Ipv6Ranges | list | map(.CidrIpv6))
    + (.PrefixListIds | list | map(.PrefixListId)))[] as $source
| select((($rule.IpProtocol == "tcp" and $rule.FromPort == 8080 and $rule.ToPort == 8080)
    or ($rule.IpProtocol == "tcp" and $rule.FromPort == 22 and $rule.ToPort == 22
      and ($source == $office or $source == $address + "/32"))) | not)
| (if $rule.IpProtocol == "-1" then "everything" else $rule.IpProtocol + " " + ([$rule.FromPort, $rule.ToPort] | unique | map(tostring) | join("-")) end)
  + " from " + (if $names[$source] then "the group " + $names[$source] else $source end) + " (in the group " + $group + ")"'
  # Is port 8080 open for everybody? true or false.
  WORLD="[$MINE"'
| .IpPermissions[] | select(.IpProtocol == "-1" or (.IpProtocol == "tcp" and .FromPort <= 8080 and .ToPort >= 8080))
| .IpRanges | list | .[].CidrIp] | any(. == "0.0.0.0/0")'
  # rules <jq program> <instance id>
  rules() {
    jq -n -r --slurpfile servers "$DIR/servers" --slurpfile groups "$DIR/groups" --arg id "$2" --arg office "$OFFICE_GROUP" \
      --arg address "$OFFICE_PRIVATE" "$1" 2>/dev/null
  }

  MOVED=no
  if [[ ", $(group_names "$VISITOR"), " == *", office, "* ]]; then MOVED=yes; fi
  # Why nothing here can be believed: without the filter everybody gets everywhere, and a line about an open port would pass
  # without any rule.
  LOST=""
  if [ "$(got control-here 22)" != open ] || [ "$(got control-office 22)" != silent ]; then
    LOST="from office, the check reaches the server visitor over SSH, or this VM doesn't, and visitor's group says otherwise. Have you changed the group visitor?"
  fi
  declare -A RULE RULE_RC
  for server in "${SERVERS[@]}"; do
    read -r name id _ <<<"$server"
    foreign=$(rules "$FOREIGN" "$id"; echo "rc=$?")
    RULE_RC[$name]=${foreign##*rc=}
    RULE[$name]=$(head -n 1 <<<"${foreign%rc=*}" | plain 200)
    # The filter may miss only this server: it answers where none of its rules lets anybody in.
    if [ "${RULE_RC[$name]}" = 0 ] && [ -z "${RULE[$name]}" ] && [ "$MOVED" = no ] &&
      [[ "$(got "$name-here" 22) $(got "$name-here" "$OTHER_PORT") $(got "$name-visitor" 22) $(got "$name-visitor" "$OTHER_PORT")" =~ open|refused ]]; then
      LOST="$(title "$name") answers where no rule lets anybody in."
    fi
    if [ "$(got "$name-here" 8080)" = open ] && [ -n "${INSIDE[$name]}" ] && [ "$(cat "$DIR/$name-said")" != "${INSIDE[$name]}" ]; then
      LOST="at the address of $(title "$name") the app says something else than inside of it, so it may be another server."
    fi
  done
  if [ -n "$LOST" ]; then
    for message in "$M_ALL" "$M_SSH" "$M_VISITOR" "$M_REST"; do check "$message" false; done
    info "The test itself didn't work: $LOST Check again in a moment. If it stays like this, click Reset."
  else
    W_ALL="" W_SSH="" W_VISITOR="" W_REST="" VISITOR_KNOWN=yes REST_KNOWN=yes
    for server in "${SERVERS[@]}"; do
      read -r name id address <<<"$server"
      what=$(title "$name")
      groups=$(group_names "$id")
      foreign=${RULE[$name]}
      here=$(got "$name-here" 8080) visitor=$(got "$name-visitor" 8080)

      # Port 8080
      if [ -z "$W_ALL" ]; then
        if [ -z "$here" ] || [ -z "$visitor" ]; then
          W_ALL=$BROKEN
        elif [ "$here$visitor" = openopen ]; then
          case "$(rules "$WORLD" "$id")" in
            true) ;;
            false) W_ALL="From here and from visitor, port 8080 of $what is open, but its groups don't let in everybody: that is 0.0.0.0/0." ;;
            *) W_ALL=$BROKEN ;;
          esac
        elif [ "$here" = refused ] || [ "$visitor" = refused ]; then
          W_ALL="The way to port 8080 of $what is open, but no program listens there for others. Does the app run, and without HOST=127.0.0.1?"
        elif [ "$groups" = default ] && [ "$name" = new ]; then
          W_ALL="A new server from the template is in the group default, and not in yours. Does the template name your group by its ID, in SecurityGroupIds?"
        else
          from=visitor
          [ "$here" = open ] || from="this VM"
          W_ALL="Nothing comes back from port 8080 of $what, asked from $from. Its groups: $groups. Has one of them a rule for tcp 8080 from 0.0.0.0/0?"
        fi
      fi

      # SSH from office
      if [ -z "$W_SSH" ]; then
        case "$(got "$name-office" 22)" in
          open)
            if [ ! -s "$DIR/key.txt" ]; then
              W_SSH="Port 22 is open for office, but there is no private key in ~/.ssh/web-key, or you can't read it."
            elif [ -z "$KEY_MODE" ]; then
              W_SSH=$BROKEN
            elif [[ ! $KEY_MODE =~ ^[0-7]?00$ ]]; then
              # The check's own copy would work, but the learner's ssh doesn't take such a file.
              W_SSH="Port 22 is open for office, but others can read your private key too, and then ssh doesn't take it: chmod 600 ~/.ssh/web-key"
            elif [ "$(cat "$DIR/$name-login" 2>/dev/null)" != 0 ]; then
              pair=$(server_has "$id" .KeyName)
              if [ -z "$(server_has "$id" .InstanceId)" ] || [ -z "$(of pairs '.KeyPairs | length')" ]; then
                W_SSH=$BROKEN
              elif [ -z "$pair" ]; then
                W_SSH="Port 22 is open for office, but $what was started without a key pair (KeyName), so it lets nobody in."
              elif ! of pairs '.KeyPairs[].KeyName' | grep -qxF -- "$pair"; then
                W_SSH="Port 22 is open for office, but $what was started with the key pair $pair, and there is no such pair: aws ec2 describe-key-pairs"
              else
                W_SSH="Port 22 is open for office, but $what doesn't take the key in ~/.ssh/web-key. It was started with the key pair $pair. Is that the private part of it, and without a passphrase?"
              fi
            fi
            ;;
          refused) W_SSH="The way to port 22 of $what is open, but no SSH server listens there." ;;
          silent) W_SSH="From office, nothing comes back from port 22 of $what. Its groups: $groups. Has one of them a rule for tcp 22 from the group office?" ;;
          *) W_SSH=$BROKEN ;;
        esac
      fi

      # SSH from visitor
      if [ -z "$W_VISITOR" ]; then
        case "$(got "$name-visitor" 22)" in
          silent) [ "$visitor" = open ] || VISITOR_KNOWN=no ;;
          open | refused)
            if [ "$MOVED" = yes ]; then
              W_VISITOR="visitor gets to port 22 of $what, because visitor is in the group office. Take it out, or click Reset."
            elif [ -n "$foreign" ]; then
              W_VISITOR="visitor gets to port 22 of $what. A rule lets in more than office: $foreign"
            else
              W_VISITOR=$BROKEN
            fi
            ;;
          *) W_VISITOR=$BROKEN ;;
        esac
      fi

      # All the rest: read, and tried where the answer must be nothing.
      if [ -z "$W_REST" ]; then
        if [ "${RULE_RC[$name]}" != 0 ]; then
          W_REST=$BROKEN
        elif [ -n "$foreign" ]; then
          W_REST="For $what there is a rule too many or too wide: $foreign"
        elif [ "$here$visitor" != openopen ]; then
          REST_KNOWN=no
        elif [ "$(got "$name-here" 22)$(got "$name-here" "$OTHER_PORT")$(got "$name-visitor" "$OTHER_PORT")" != silentsilentsilent ]; then
          W_REST=$BROKEN
        fi
      fi
    done
    line "$M_ALL" "$W_ALL"
    line "$M_SSH" "$W_SSH"
    FIRST="First port 8080 has to be open and the app has to answer: otherwise nobody knows why nothing comes back."
    if [ -z "$W_VISITOR" ] && [ "$VISITOR_KNOWN" = no ]; then
      later "that $M_VISITOR. $FIRST"
    else
      line "$M_VISITOR" "$W_VISITOR"
    fi
    if [ -z "$W_REST" ] && [ "$REST_KNOWN" = no ]; then
      later "that nothing else is open. $FIRST"
    else
      line "$M_REST" "$W_REST"
    fi
  fi
fi

# --- What is only read: the user data ---

# has_secret: stdin has one of the old server's secrets, or something that looks like a key.
mapfile -t SECRETS < <(cat "$STATE/secrets" 2>/dev/null)
has_secret() {
  local text entry
  text=$(cat)
  for entry in "${SECRETS[@]}"; do [[ -n $entry && $text == *"$entry"* ]] && return 0; done
  grep -qE '(^|[^A-Z0-9])(AKIA|ASIA)[A-Z0-9]{16}([^A-Z0-9]|$)|BEGIN [A-Z ]*PRIVATE KEY' <<<"$text"
}
# look: stdin is user data as AWS gives it, base64. 0: a secret is in it, 1: none, 2: nobody can say.
# The emulator and cloud-init unpack what is packed again (gzip, base64), so this does it too, layer by layer: the emulator
# goes 5 deep. What a script puts together by itself isn't seen here.
look() {
  local data=$DIR/layer text
  head -c 1000001 >"$data"
  for _ in 1 2 3 4 5 6 7; do
    [ "$(stat -c %s "$data")" -le 1000000 ] || return 2
    ! tr -d '\0' <"$data" | has_secret || return 0
    if [ "$(head -c 2 "$data" | od -An -tx1 | tr -d ' ')" = 1f8b ]; then
      gzip -dc <"$data" 2>/dev/null | head -c 1000001 >"$data.next"
    else
      text=$(tr -d ' \t\r\n\0' <"$data")
      # Base64 without its padding is taken as well.
      case $((${#text} % 4)) in 2) text+="==" ;; 3) text+="=" ;; esac
      [ -n "$text" ] || return 1
      if ! base64 -d <<<"$text" >"$data.next" 2>/dev/null; then
        # No base64, or one with a wrong character in it: what can be read all the same is looked at, too.
        ! base64 -di <<<"$text" 2>/dev/null | tr -d '\0' | has_secret || return 0
        return 1
      fi
    fi
    mv "$data.next" "$data"
  done
  return 2
}
PACKED="is packed so often, or is so big, that the check can't look into it. Give the script itself, as base64 once."
if [ "$TEMPLATE" = unknown ] || [ "${#SECRETS[@]}" != 3 ]; then
  line "$M_SECRET" "$BROKEN"
elif [ "$TEMPLATE" = no ]; then
  later "that $M_SECRET. First there has to be a template."
else
  WHY="" LOOKED=0
  while read -r version text; do
    [ -n "$version" ] || continue
    LOOKED=$((LOOKED + 1))
    look <<<"$text"
    case $? in
      0) WHY="Version $version of the template has a key or a password in its user data, and everybody who may read templates or log in to a server sees it. The app needs none. A version can't be changed: make a new one, make it the default, and delete this one (delete-launch-template-versions)." ;;
      1) continue ;;
      *) WHY="The user data in version $version of the template $PACKED" ;;
    esac
    break
  done < <(of versions '.LaunchTemplateVersions[] | "\(.VersionNumber) \(.LaunchTemplateData.UserData // "")"')
  if [ -z "$WHY" ] && [ "$LOOKED" != "$(of versions '.LaunchTemplateVersions | length')" ]; then WHY=$BROKEN; fi
  if [ -z "$WHY" ] && [ -n "$WEB" ]; then
    if ! devlab_cloud_root ec2 describe-instance-attribute --instance-id "$WEB" --attribute userData --query UserData.Value \
      --output text >"$DIR/web-data" 2>/dev/null || [ ! -s "$DIR/web-data" ]; then
      WHY=$BROKEN
    else
      look <"$DIR/web-data"
      case $? in
        0) WHY="web-1 was started with a key or a password in its user data. Terminate it and start a new one from the clean template." ;;
        1) ;;
        *) WHY="The user data of web-1 $PACKED" ;;
      esac
    fi
  fi
  line "$M_SECRET" "$WHY"
fi

end
