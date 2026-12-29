#!/usr/bin/env bash
# Lab 6.6 check. It compares what AWS lists now with what setup has written down (for root only): every thing, used and unused,
# and the right answers. After the clean-up nobody could count them any more. It only reads, and makes nothing in the account.
#
# A list that doesn't come isn't an empty one: "nothing unused is left" and "it is gone" count only with every list that they need.
#
# The answers are the learner's: read as `learner`, with limits, as data. What is printed of them, and of the learner's tags and
# names, has only plain characters.
#
# The second region is a part of the task. So no reason names it, or an ID in it, before the learner has changed something there.
# (A server that is stopped is no sign of that: `docker stop floci` stops them all.)
#
# What waits in the background gives the check's lock (9) back: a check that is killed must not hold it.
# shellcheck source=/dev/null
source /opt/devlab/lib/check.sh
# shellcheck source=/dev/null
source /opt/devlab/lib/cloud.sh
cd / || exit 1

STATE=/var/lib/devlab/6.6-the-bill
ANSWER_FILE=/home/learner/bill/answer.txt
HERE=$DEVLAB_CLOUD_REGION
# More buckets than this would take too long; the lab has two.
MOST_BUCKETS=16
DIR=""

# line <message> <reason, or "" when all is well>: PASS, or FAIL and why.
line() {
  if [ -z "$2" ]; then check "$1" true; else check "$1" false; info "$2"; fi
}
BROKEN="The test itself didn't work: the emulator doesn't answer as it should. Check again in a moment. If it stays like this, click Reset."

M_MOST="the answer names the most expensive unused thing"
M_SUM="the answer has the right sum of all unused things"
M_HERE="in $HERE, nothing unused is left"
M_AWAY="outside of $HERE, nothing unused is left"
M_USED="everything in use is still there, and works together as before"
M_OWNER="every server and disk that is left has the right tag owner"
M_BUCKET="every bucket has the right tag owner"

# --- Asking ---

# ask <file> <aws arguments...>: an answer of AWS, in the background; `wait` afterwards. Its errors are in <file>-error, and
# <file>-rc is 0 when it came. No answer that is asked for here can be empty.
ask() {
  local file=$DIR/$1
  shift
  (
    exec 9>&-
    devlab_cloud_root "$@" --output json >"$file" 2>"$file-error" && [ -s "$file" ]
    echo $? >"$file-rc"
  ) &
}
# came <file...>: AWS has answered all of these.
came() {
  local file
  for file in "$@"; do [ "$(cat "$DIR/$file-rc" 2>/dev/null)" = 0 ] || return 1; done
}
# plain: only what a name, an address or an id has, on one line.
plain() { tr -cd 'A-Za-z0-9:/_+=,.@* ()-' | cut -c 1-"${1:-100}"; }

# --- Is the cloud there? ---

# After a restart Docker may still be on its way.
if [ "$(systemctl is-active docker)" = activating ]; then devlab_cloud_until 60 systemctl is-active --quiet docker; fi
if ! systemctl is-active --quiet docker || ! devlab_cloud_until 60 devlab_cloud_services_ok; then
  check "the cloud answers" false
  if ! systemctl is-active --quiet docker; then
    info "Docker doesn't run in this VM, and the cloud runs in it: sudo systemctl start docker"
  elif [ -z "$(timeout -k 5 20 docker ps -q --filter 'name=^/floci$')" ]; then
    info "The emulator of the cloud doesn't run: docker ps -a, then sudo docker start floci"
  else
    info "The emulator of the cloud doesn't answer as it should. If it stays like this, click Reset."
  fi
  finish
fi
devlab_cloud_alone

# --- What setup has written down ---

# Every thing by its ID. USE is `used` or `unused`; HOLDER is the server that it was attached to; AWAKE is the price if it ran.
declare -A USE=() REGION=() KIND=() PRICE=() AWAKE=() OWNER=() HOLDER=() LABEL=()
IDS=()
AWAY=""
while read -r use region kind id price awake owner holder label; do
  [ -n "$label" ] || continue
  IDS+=("$id")
  USE[$id]=$use REGION[$id]=$region KIND[$id]=$kind PRICE[$id]=$price AWAKE[$id]=$awake
  OWNER[$id]=$owner HOLDER[$id]=$holder LABEL[$id]=$label
  case "$region" in "$HERE" | -) ;; *) AWAY=$region ;; esac
done < <(cat "$STATE/notes" 2>/dev/null)
read -r MOST SUM < <(cat "$STATE/answer" 2>/dev/null)
if [ -z "$AWAY" ] || [[ ! ${MOST:-} =~ ^[a-z]+-[0-9a-f]+$ || ! ${SUM:-} =~ ^[0-9]+$ ]]; then
  check "the check has its notes from the start of the lab" false
  info "They are gone, and without them nothing can be compared. Click Reset."
  finish
fi
DIR=$(devlab_cloud_temp folder) || exit 1
trap 'rm -rf "${DEVLAB_CLOUD_WORK:?}"' EXIT
trap 'exit 1' INT TERM HUP

# --- What is there now ---

# used_awake: no server that should run is written down as stopped.
used_awake() {
  local id state
  for id in "${IDS[@]}"; do
    [ "${USE[$id]} ${KIND[$id]}" = "used server" ] && [ "${PRICE[$id]}" != 0 ] || continue
    state=$(devlab_cloud_root ec2 describe-instances --region "${REGION[$id]}" --instance-ids "$id" \
      --query 'Reservations[0].Instances[0].State.Name' --output text 2>/dev/null) || return 1
    [[ $state != stop* ]] || return 1
  done
}
# just_started: Floci runs for less than two minutes. After a restart of the VM it starts its servers again, and they need a
# moment. (devlab_cloud_machines_ok looks only into one region, and would wait each time when the learner has stopped shop.)
just_started() {
  local started
  started=$(timeout -k 5 10 docker inspect -f '{{.State.StartedAt}}' floci 2>/dev/null) &&
    started=$(date -d "$started" +%s 2>/dev/null) && [ $(($(date +%s) - started)) -lt 120 ]
}
if just_started; then devlab_cloud_until 20 used_awake; fi

for region in "$HERE" "$AWAY"; do
  ask "$region-servers" ec2 describe-instances --region "$region"
  ask "$region-disks" ec2 describe-volumes --region "$region"
  ask "$region-addresses" ec2 describe-addresses --region "$region"
  ask "$region-snapshots" ec2 describe-snapshots --owner-ids self --region "$region"
done
ask buckets s3api list-buckets
# A bucket that was deleted and made again has the same name, and nothing in it. Setup has put a readme.txt into each.
for id in "${IDS[@]}"; do
  if [ "${KIND[$id]}" = bucket ]; then ask "readme-$id" s3api head-object --bucket "$id" --key readme.txt; fi
done
wait
# An answer that says nothing about the file is none.
for id in "${IDS[@]}"; do
  if [ "${KIND[$id]}" != bucket ] || ! came "readme-$id"; then continue; fi
  jq -e '.ETag | type == "string"' "$DIR/readme-$id" >/dev/null 2>&1 || echo 1 >"$DIR/readme-$id-rc"
done

# Each list as "<region> <kind> <id> <state> <server it is attached to, or -> <its owner tag>". The last one is "=<value>" in small
# letters, or "empty", "case" (the key is written in another way) or "none". A letter that isn't English is a "?" in the value: it
# is an owner, but none of the inventory's.
# shellcheck disable=SC2016 # jq's variables
OWNER_TAG='
def owner: (.Tags // []) as $tags
  | ([$tags[] | select(.Key == "owner") | .Value // ""] | first) as $value
  | if $value != null then
      ($value | ascii_downcase | gsub("\\s+"; " ") | gsub("[^ -~]+"; "?") | gsub("[^a-z0-9_.@?-]+"; " ")
        | ltrimstr(" ") | rtrimstr(" ")) as $clean
      | if ($value | test("\\S") | not) then "empty" elif $clean == "" then "=?" else "=" + $clean end
    elif any($tags[]; (.Key | ascii_downcase | gsub("[^a-z]"; "")) == "owner") then "case"
    else "none" end;
def dash: if . == null or . == "" then "-" else . end;
'
declare -A NOW_STATE=() NOW_HOLDER=() NOW_OWNER=() NOW_REGION=() NOW_KIND=()
# read_list <file> <region> <jq program>: into the tables above. An answer without its list counts as one that hasn't come.
read_list() {
  local region kind id state holder owner
  came "$1" || return 0
  if ! jq -r --arg region "$2" "$OWNER_TAG$3" "$DIR/$1" >"$DIR/$1-table" 2>/dev/null; then
    echo 1 >"$DIR/$1-rc"
    return 0
  fi
  while read -r region kind id state holder owner; do
    [ -n "$owner" ] || continue
    NOW_REGION[$id]=$region NOW_KIND[$id]=$kind NOW_STATE[$id]=$state NOW_HOLDER[$id]=$holder NOW_OWNER[$id]=$owner
  done <"$DIR/$1-table"
}
# A list has to be one: with something else jq would say "null", and that is no empty list.
# shellcheck disable=SC2016 # jq's variables
for region in "$HERE" "$AWAY"; do
  # A server that is terminated stays in the list for an hour.
  read_list "$region-servers" "$region" 'if (.Reservations | type) != "array" then error("no list") else . end
    | .Reservations[].Instances[] | select(.State.Name | IN("pending", "running", "stopping", "stopped"))
    | "\($region) server \(.InstanceId) \(.State.Name) - \(owner)"'
  read_list "$region-disks" "$region" 'if (.Volumes | type) != "array" then error("no list") else . end
    | .Volumes[] | "\($region) disk \(.VolumeId) \(.State | dash) \((.Attachments // [])[0].InstanceId | dash) \(owner)"'
  read_list "$region-addresses" "$region" 'if (.Addresses | type) != "array" then error("no list") else . end
    | .Addresses[] | "\($region) address \(.AllocationId) here \(.InstanceId | dash) \(owner)"'
  read_list "$region-snapshots" "$region" 'if (.Snapshots | type) != "array" then error("no list") else . end
    | .Snapshots[] | "\($region) snapshot \(.SnapshotId) \(.State | dash) - \(owner)"'
done
BUCKETS=()
if came buckets; then
  if jq -r 'if (.Buckets | type) != "array" then error("no list") else . end | .Buckets[].Name' "$DIR/buckets" \
    >"$DIR/bucket-names" 2>/dev/null; then
    mapfile -t BUCKETS <"$DIR/bucket-names"
  else
    echo 1 >"$DIR/buckets-rc"
  fi
fi

# all_came <region>: the four lists of this region are here.
all_came() { came "$1-servers" "$1-disks" "$1-addresses" "$1-snapshots"; }
there() { [ -n "${NOW_STATE[$1]:-}" ]; }

# Has the learner changed something in the second region? Then its name is no secret any more.
FOUND=no
if all_came "$AWAY"; then
  for id in "${IDS[@]}"; do
    [ "${REGION[$id]}" = "$AWAY" ] || continue
    if ! there "$id" || [ "${NOW_OWNER[$id]}" != none ]; then
      FOUND=yes
    elif [[ ${KIND[$id]} == disk || ${KIND[$id]} == address ]] && [ "${NOW_HOLDER[$id]}" != "${HOLDER[$id]}" ]; then
      FOUND=yes
    fi
  done
fi
# Has something unused been deleted already? Then it isn't in any list any more.
DELETED=""
for region in "$HERE" "$AWAY"; do
  all_came "$region" || continue
  for id in "${IDS[@]}"; do
    if [ "${USE[$id]}" = unused ] && [ "${REGION[$id]}" = "$region" ] && ! there "$id"; then
      DELETED=" (What you have deleted isn't in any list any more. If you haven't written it down, click Reset: then there is a new account, with other numbers.)"
    fi
  done
done

# The unused server that ran at the start. When the learner has stopped or deleted it before adding up, the sum is the right one
# without its price, and another thing is the most expensive one.
TEST="" ASIDE=no NEXT=0
for id in "${IDS[@]}"; do
  if [ "${USE[$id]} ${KIND[$id]}" = "unused server" ] && [ "${PRICE[$id]}" != 0 ]; then TEST=$id; fi
done
if [ -n "$TEST" ] && came "$AWAY-servers"; then
  if ! there "$TEST" || [[ ${NOW_STATE[$TEST]} == stop* ]]; then ASIDE=yes; fi
fi
for id in "${IDS[@]}"; do
  if [ "${USE[$id]}" = unused ] && [ "$id" != "$TEST" ] && [ "${PRICE[$id]}" -gt "$NEXT" ]; then NEXT=${PRICE[$id]}; fi
done
AT_START="It is stopped or gone now, but at the start it ran, and what counts is how everything was at the start."

# --- The answers ---

devlab_cloud_learner head -c 4096 "$ANSWER_FILE" | LC_ALL=C tr -cd ' -~\n' >"$DIR/answer"
# answer_of <pattern of the key, without a group>: what stands behind the last line with this key; in small letters, without spaces
# and quotes, and without a full stop at the end.
answer_of() {
  tr '[:upper:]' '[:lower:]' <"$DIR/answer" | sed -nE "s/^[[:space:]*-]*$1[[:space:]*]*[:=](.*)\$/\1/p" | tr -d " \"'\`*" | sed 's/\.$//' | grep . | tail -n 1 | cut -c 1-60
}

SAID=$(answer_of 'most[ _-]?expensive')
if [ -z "$SAID" ]; then
  line "$M_MOST" "There is no line \"most expensive:\" with an answer behind it in ~/bill/answer.txt. Write the ID there."
elif [ "$SAID" = "$MOST" ]; then
  line "$M_MOST" ""
elif [[ ! $SAID =~ ^(i|vol|eipalloc|snap)-[0-9a-f]+$ ]]; then
  line "$M_MOST" "Behind \"most expensive:\" there has to be one ID and nothing else, for example vol-0123456789abcdef0. A name or an address isn't enough: only the ID is there just once."
elif [ -z "${USE[$SAID]:-}" ]; then
  line "$M_MOST" "$SAID isn't one of the things that were there at the start. Copy the whole ID.$DELETED"
elif [ "${USE[$SAID]}" = used ]; then
  line "$M_MOST" "$SAID is in use: it is ${LABEL[$SAID]}, see ~/inventory.md. The question is only about things that nobody uses."
elif [ "$ASIDE" = yes ] && [ "$MOST" = "$TEST" ] && [ "${PRICE[$SAID]}" = "$NEXT" ]; then
  line "$M_MOST" "$SAID is the most expensive one only without ${LABEL[$TEST]}. $AT_START"
else
  line "$M_MOST" "$SAID costs \$${PRICE[$SAID]} a month, and there is something unused that costs more. Did you look into every region, and at the disks of servers that nobody uses?$DELETED"
fi

# What typical mistakes would add up to. Setup has made sure that no two of them are the same.
S_HERE=0 S_ASLEEP=0 S_SINGLE=0 S_ALL=0
for id in "${IDS[@]}"; do
  S_ALL=$((S_ALL + PRICE[$id]))
  [ "${USE[$id]}" = unused ] || continue
  S_ASLEEP=$((S_ASLEEP + AWAKE[$id]))
  if [ "${REGION[$id]}" = "$HERE" ]; then S_HERE=$((S_HERE + PRICE[$id])); fi
  if [ "${HOLDER[$id]}" = - ]; then S_SINGLE=$((S_SINGLE + PRICE[$id])); fi
done
SAID=$(answer_of sum | sed -E 's/^(\$|usd)//; s/(\$|usd|dollars?)$//; s/[.,]00?$//')
if [ -z "$SAID" ]; then
  line "$M_SUM" "There is no line \"sum:\" with an answer behind it in ~/bill/answer.txt. Write the number there."
elif [[ ! $SAID =~ ^[0-9]{1,9}$ ]]; then
  line "$M_SUM" "Behind \"sum:\" there has to be one whole number and nothing else, for example 123."
else
  SAID=$((10#$SAID))
  STOPPED=none
  if [ "$ASIDE" = yes ]; then STOPPED=$((SUM - PRICE[$TEST])); fi
  case "$SAID" in
    "$SUM") WHY="" ;;
    "$STOPPED") WHY="\$$SAID is right without the price of ${LABEL[$TEST]} itself. $AT_START Add its price." ;;
    "$S_HERE") WHY="\$$SAID is what the unused things in $HERE cost. There are more, in another region." ;;
    "$S_ASLEEP") WHY="\$$SAID is the sum with the stopped server counted as if it ran. Stopped, it costs nothing itself; only its disk does." ;;
    "$S_SINGLE") WHY="\$$SAID is right without what is attached to the servers that nobody uses: their disks, and an address. Nobody uses those either." ;;
    "$S_ALL") WHY="\$$SAID is what everything costs, also what is in use. The question is only about things that nobody uses." ;;
    *) WHY="\$$SAID isn't the right sum. Write a list: every server, disk, address and snapshot that isn't in ~/inventory.md and isn't attached to a server from there, in every region, and its price from ~/bill/prices.md." ;;
  esac
  [ -z "$WHY" ] || WHY+=$DELETED
  line "$M_SUM" "$WHY"
fi

# --- What nobody uses ---

# counted <kind...>: "1 server, 2 disks".
counted() {
  local kind text="" n
  for kind in server disk address snapshot; do
    n=$(printf '%s\n' "$@" | grep -cx "$kind")
    case "$n $kind" in
      "0 "*) continue ;;
      "1 "*) ;;
      *" address") kind=addresses ;;
      *) kind+=s ;;
    esac
    text+="${text:+, }$n $kind"
  done
  echo "$text"
}
# unused_left <region>: why something unused is left there; empty when nothing is.
unused_left() {
  local id kinds=() gone=0 why="" where=$1
  if ! all_came "$1"; then
    echo "$BROKEN"
    return
  fi
  if [ "$1" = "$AWAY" ] && [ "$FOUND" = no ]; then where=""; fi
  for id in "${IDS[@]}"; do
    [ "${USE[$id]}" = unused ] && [ "${REGION[$id]}" = "$1" ] || continue
    if ! there "$id"; then
      gone=$((gone + 1))
      continue
    fi
    kinds+=("${KIND[$id]}")
    if [ -z "$why" ] && [ "${HOLDER[$id]}" != - ] && ! there "${HOLDER[$id]}"; then
      why=" ${LABEL[${HOLDER[$id]}]^} is gone, but its ${KIND[$id]} $id has stayed behind and goes on costing."
    elif [ -z "$why" ] && [ "${KIND[$id]} ${PRICE[$id]}" != "server 0" ] && [[ ${NOW_STATE[$id]} == stop* ]]; then
      why=" ${LABEL[$id]^} is only stopped. Its disks go on costing, and nobody needs it: terminate it."
    fi
  done
  [ "${#kinds[@]}" -gt 0 ] || return
  if [ -z "$where" ]; then
    echo "There are more things that nobody uses, but not in $HERE. Look into every region: aws ec2 describe-regions shows their names."
  elif [ "$gone" = 0 ]; then
    # How many there are is a part of the task: that comes only when the learner has begun to delete.
    echo "Nothing unused has been deleted in $where yet.$why"
  else
    echo "Still there in $where, and nobody uses it: $(counted "${kinds[@]}").$why"
  fi
}
line "$M_HERE" "$(unused_left "$HERE")"
line "$M_AWAY" "$(unused_left "$AWAY")"

# --- What is in use ---

# used_changed <id>: what has happened to this used thing; empty when nothing has.
used_changed() {
  local id=$1 label=${LABEL[$1]^} region="" device=/dev/xvda
  if [ "${KIND[$id]}" = bucket ]; then
    if ! printf '%s\n' "${BUCKETS[@]}" | grep -qxF -- "$id"; then
      echo "$label is gone, and it was in use. Only Reset brings back what was in it."
    elif ! came "readme-$id"; then
      case "$(devlab_cloud_error "$DIR/readme-$id-error")" in
        404 | NoSuchKey | NotFound) echo "$label is there, but its file readme.txt isn't in it any more, and it was in use. Only Reset brings back what was in it." ;;
        403 | AccessDenied) echo "$label doesn't let the check look for its file readme.txt. Look at its policy: aws s3api get-bucket-policy --bucket $id" ;;
        *) echo "$BROKEN" ;;
      esac
    fi
    return
  fi
  [ "${REGION[$id]}" = "$HERE" ] || region=" --region ${REGION[$id]}"
  if ! there "$id"; then
    case "${KIND[$id]}" in
      address) echo "$label ($id) was released, but it is in use: our customers have it in their firewalls. Nobody gets the same address again for sure. Click Reset." ;;
      snapshot) echo "$label is gone, and ~/inventory.md says who needs it. A deleted snapshot doesn't come back: click Reset." ;;
      *) echo "$label ($id) is gone, and it was in use: see ~/inventory.md. It doesn't come back: click Reset." ;;
    esac
  elif [ "${HOLDER[$id]}" != - ] && [ "${NOW_HOLDER[$id]}" != "${HOLDER[$id]}" ]; then
    case "${KIND[$id]}" in
      address) echo "$label ($id) isn't attached to it any more, so customers don't reach it. Give it back: aws ec2 associate-address$region --allocation-id $id --instance-id ${HOLDER[$id]}" ;;
      *)
        [[ ${LABEL[$id]} != "the second disk"* ]] || device=/dev/xvdb
        echo "$label ($id) isn't attached to it any more, and it needs it. Give it back: aws ec2 attach-volume$region --volume-id $id --instance-id ${HOLDER[$id]} --device $device"
        ;;
    esac
  elif [ "${KIND[$id]}" = server ] && [ "${PRICE[$id]}" != 0 ] && [[ ${NOW_STATE[$id]} == stop* ]]; then
    # The server month-end may run or not: it has work once a month.
    if [ "${REGION[$id]}" = "$AWAY" ] && [ "$FOUND" = no ]; then
      echo "$label doesn't run any more, and it is in use. Start it again, in its region, with aws ec2 start-instances."
    else
      echo "$label doesn't run any more, and it is in use. Start it again: aws ec2 start-instances$region --instance-ids $id"
    fi
  fi
}
WHY=""
if ! all_came "$HERE" || ! all_came "$AWAY" || ! came buckets; then
  WHY=$BROKEN
else
  # First what is gone for ever, and servers before their disks: that is the order of the notes. Then what isn't attached any more,
  # and only then what is stopped: a server doesn't start without its first disk.
  for pass in gone detached stopped; do
    for id in "${IDS[@]}"; do
      [ -z "$WHY" ] && [ "${USE[$id]}" = used ] || continue
      case "$pass" in
        gone) if [ "${KIND[$id]}" != bucket ] && there "$id"; then continue; fi ;;
        detached) [ "${KIND[$id]}" != server ] || continue ;;
      esac
      WHY=$(used_changed "$id")
    done
  done
fi
line "$M_USED" "$WHY"

# --- Owners ---

# owner_wrong <what it is> <its owner tag, as in the tables> <the right owner; "" when any will do>: why, or nothing.
owner_wrong() {
  case "$2" in
    none) echo "$1 has no tag owner." ;;
    empty) echo "$1 has the tag owner, but nothing in it." ;;
    case) echo "$1 has a tag that looks like owner, but the key has to be exactly owner, in small letters. For AWS, Owner is another one." ;;
    *)
      [ -z "$3" ] || [ "$2" = "=$3" ] ||
        echo "$1 has another owner in its tag than in ~/inventory.md. (A disk has the owner of its server.)"
      ;;
  esac
}
WHY="" MORE=0
if ! came "$HERE-servers" "$HERE-disks" "$AWAY-servers" "$AWAY-disks"; then
  WHY=$BROKEN
else
  # In a fixed order: a table has none. What is to be deleted needs no owner; what the learner has made does.
  while read -r id; do
    [ -n "$id" ] && [[ ${NOW_KIND[$id]} == server || ${NOW_KIND[$id]} == disk ]] && [ "${USE[$id]:-}" != unused ] || continue
    owner=${OWNER[$id]:-}
    if [ "${NOW_REGION[$id]}" = "$AWAY" ] && [ "$FOUND" = no ]; then
      what="A ${NOW_KIND[$id]} in another region than $HERE"
    else
      what="${LABEL[$id]:-a ${NOW_KIND[$id]} that you have made}"
      what="${what^} ($id in ${NOW_REGION[$id]})"
    fi
    why=$(owner_wrong "$what" "${NOW_OWNER[$id]}" "$owner")
    [ -n "$why" ] || continue
    if [ -z "$WHY" ]; then WHY=$why; else MORE=$((MORE + 1)); fi
  done < <(printf '%s\n' "${IDS[@]}" "${!NOW_KIND[@]}" | awk '!seen[$0]++' | while read -r id; do if there "$id"; then echo "$id"; fi; done)
  case "$MORE" in
    0) ;;
    1) WHY+=" And there is one more server or disk whose tag isn't right." ;;
    *) WHY+=" And there are $MORE more servers or disks whose tag isn't right." ;;
  esac
fi
line "$M_OWNER" "$WHY"

WHY="" MORE=0
if ! came buckets; then
  WHY=$BROKEN
elif [ "${#BUCKETS[@]}" -gt "$MOST_BUCKETS" ]; then
  WHY="There are ${#BUCKETS[@]} buckets, and the check looks at $MOST_BUCKETS at most. Delete those that you have made."
elif ! printf '%s\n' "${BUCKETS[@]}" | grep -qE '^acme-(invoices|pictures)$'; then
  WHY="The buckets of ~/inventory.md aren't there any more. Click Reset."
else
  # Eight at a time. When one doesn't answer, the others wouldn't either, and each would take a minute.
  for ((n = 0; n < ${#BUCKETS[@]}; n += 8)); do
    for ((i = n; i < n + 8 && i < ${#BUCKETS[@]}; i++)); do ask "bucket-$i" s3api get-bucket-tagging --bucket "${BUCKETS[i]}"; done
    wait
    for ((i = n; i < n + 8 && i < ${#BUCKETS[@]}; i++)); do
      bucket=${BUCKETS[i]}
      what="The bucket $(plain 63 <<<"$bucket")"
      if came "bucket-$i"; then
        tag=$(jq -r "$OWNER_TAG"'if (.TagSet | type) != "array" then error("no list") else {Tags: .TagSet} | owner end' "$DIR/bucket-$i" 2>/dev/null)
      else
        case "$(devlab_cloud_error "$DIR/bucket-$i-error")" in
          NoSuchTagSet) tag=none ;;
          AccessDenied) tag=denied ;;
          *) tag="" ;;
        esac
      fi
      case "$tag" in
        "")
          WHY=$BROKEN MORE=0
          break 2
          ;;
        denied) why="$what doesn't let even the root of the account read its tags. Look at its policy: aws s3api get-bucket-policy" ;;
        *) why=$(owner_wrong "$what" "$tag" "${OWNER[$bucket]:-}") ;;
      esac
      [ -n "$why" ] || continue
      if [ -z "$WHY" ]; then WHY=$why; else MORE=$((MORE + 1)); fi
    done
  done
  case "$MORE" in
    0) ;;
    1) WHY+=" And there is one more bucket whose tag isn't right." ;;
    *) WHY+=" And there are $MORE more buckets whose tag isn't right." ;;
  esac
fi
line "$M_BUCKET" "$WHY"

finish
