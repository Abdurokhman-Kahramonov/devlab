#!/usr/bin/env bash
# Lab 6.3 check. Everything that can be tried is tried (D90): by a stranger without a key, with the old key, with the learner's
# link, and with the role of a server that the check starts from the template `price-page`, without a hand. "Refused" counts only
# when the emulator proves at the same time that it refuses at all (devlab_cloud_enforced, D86). What nobody answers is unknown,
# and nothing unknown passes.
#
# A server without a role has the root's keys in its environment here (the emulator's own way), so its page can show the prices
# without any right. So the page counts only when the server has a role, and the role's keys come from the metadata address.
#
# The link in ~/link.txt is the learner's: read as `learner`, taken only when it leads to one file of this VM's cloud and has
# nothing but the characters of such a link, given to curl through stdin, and never printed. No redirects, a limit for time and size.
#
# The role is asked only for things that change nothing, or that the check takes back: files with its own names, and a public policy
# that the block has just refused the root.
#
# What waits in the background, or in $(...), gives the check's lock (9) back: a check that is killed must not hold it.
# shellcheck disable=SC2016 # a $ in single quotes belongs to jq, or to the shell in a server
# shellcheck source=/dev/null
source /opt/devlab/lib/check.sh
# shellcheck source=/dev/null
source /opt/devlab/lib/cloud.sh
cd / || exit 1

STATE=/var/lib/devlab/6.3-files-without-keys
ORIGINALS=$STATE/originals
BUCKET=acme-price-lists
URL=$DEVLAB_CLOUD_URL/$BUCKET
LOST=prices/2026-11.csv
PAGE_FILE=prices/2026-12.csv
CONTRACT=contracts/karim-2027.txt
OTHER_CONTRACT=contracts/salima-2027.txt
LINK_FILE=/home/learner/link.txt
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
DENIED="The bucket's policy refuses even the root of the account, with which the check looks into it. Take the \"Deny\" for everybody out of it: aws s3api get-bucket-policy --bucket $BUCKET. If AWS refuses you that, too, only Reset helps."

M_STRANGER="a stranger can't list, read, write or delete anything in the bucket"
M_BLOCK="nobody can open the bucket to the world again with a policy"
M_BACK="$LOST is back, exactly as it was"
M_VERSIONS="versions are on: a file that is written twice has two"
M_PAGE="a new server from the template price-page shows this month's prices"
M_READ="its role can read every price list under prices/"
M_LIMIT="its role can't do more: no contracts, no writing or deleting, no IAM"
M_TRUST="only servers can take on the role (as written)"
M_DATA="no key is in the template's user data"
M_KEY="the old key is refused, and its user has no active key any more"
M_LINK="the link in ~/link.txt opens Karim's contract and nothing else, and it ends"

# --- Asking ---

# go <command...>: in the background; `wait` afterwards.
go() { "$@" 9>&- & }
# ask <file> <aws arguments...>: an answer of AWS, for `go`. Its errors are in <file>-error, and <file>-rc is 0 when it came. No
# answer that is asked for here can be empty, so an empty one is none.
ask() {
  local file=$DIR/$1
  shift
  devlab_cloud_root "$@" --output json >"$file" 2>"$file-error" && [ -s "$file" ]
  echo $? >"$file-rc"
}
# came <file>: AWS has answered.
came() { [ "$(cat "$DIR/$1-rc" 2>/dev/null)" = 0 ]; }
# error_of <file>: AWS's code for the error of this answer; empty when there is none.
error_of() { devlab_cloud_error "$DIR/$1-error" 2>/dev/null; }
# denied <file...>: the root was refused one of these. Only a "Deny" in the bucket's policy does that.
denied() {
  local file
  for file in "$@"; do
    if [[ $(error_of "$file") =~ ^(AccessDenied|403)$ ]]; then return 0; fi
  done
  return 1
}
# silent <file...>: one of these has neither an answer nor an error of AWS's own. Then the emulator hangs.
silent() {
  local file
  for file in "$@"; do
    if ! came "$file" && [ -z "$(error_of "$file")" ]; then return 0; fi
  done
  return 1
}
# of <file> <jq arguments...>: a value from one of these answers.
of() { jq -r "${@:2}" "$DIR/$1" 2>/dev/null; }
# plain: only what a name, an address or an id has, on one line.
plain() { tr -cd 'A-Za-z0-9:/_+=,.@%* ()-' | cut -c 1-"${1:-300}"; }

# try <file> <aws arguments...>: with the role's keys, for `go`; its answer in the file: 0 refused, 1 allowed, 2 nobody knows. As
# devlab_cloud_refused, but it knows two errors that only somebody with the right gets: there is no policy to read, and the block
# refuses a public one. Who may read or upload something gets at least some JSON, so an empty answer says nothing.
try() {
  local file=$DIR/$1 rc=2
  shift
  ulimit -f 10240
  if devlab_cloud_as role "$@" >"$file-answer" 2>"$file-error"; then
    if [[ $2 != @(get-*|list-*|put-object) ]] || [ -s "$file-answer" ]; then rc=1; fi
  else
    case "$(devlab_cloud_error "$file-error")" in
      AccessDenied | AccessDeniedException) if grep -q BlockPublicPolicy "$file-error"; then rc=1; else rc=0; fi ;;
      NoSuchBucketPolicy) rc=1 ;;
    esac
  fi
  echo "$rc" >"$file"
}
tried() { cat "$DIR/$1" 2>/dev/null; }

# fail_all <reason>: without this nothing can be tested, and waiting for more answers would only take time.
fail_all() {
  local message
  # shellcheck disable=SC2046 # process ids
  { kill $(jobs -p); wait; } 2>/dev/null
  for message in "$M_STRANGER" "$M_BLOCK" "$M_BACK" "$M_VERSIONS" "$M_PAGE" "$M_READ" "$M_LIMIT" "$M_TRUST" "$M_DATA" "$M_KEY" "$M_LINK"; do
    check "$message" false
  done
  info "$1"
  finish
}

# --- Cleaning up ---

# The check's files in Acme's bucket, with all their versions. Only names that this check makes, or lets the role try to make.
files_back() {
  local list version key rc=0
  list=$(devlab_cloud_root s3api list-object-versions --bucket "$BUCKET" --output json 2>"$DIR/files-error") || return 1
  while read -r version key; do
    [ -n "$key" ] || continue
    devlab_cloud_root s3api delete-object --bucket "$BUCKET" --key "$key" --version-id "$version" >/dev/null 2>>"$DIR/files-error" || rc=1
  done < <(jq -r '((.Versions // []) + (.DeleteMarkers // []))[]
    | select(.Key | test("^((prices|contracts)/)?devlab-check-[0-9a-f]+(-[a-z]+)?(\\.(csv|txt))?$")) | "\(.VersionId) \(.Key)"' <<<"$list")
  return "$rc"
}
# A public policy, which has to be refused. It opens only a file that doesn't exist; for AWS and for the emulator it is public all
# the same.
PUBLIC_POLICY='{"Version":"2012-10-17","Statement":[{"Effect":"Allow","Principal":"*","Action":"s3:GetObject","Resource":"arn:aws:s3:::'$BUCKET'/devlab-check-none"}]}'
# keep_policy: writes down the bucket's policy, before PUBLIC_POLICY is tried. The file is empty when there is none, so an empty
# answer isn't believed. Two steps: a file that is only half written would be taken for the learner's policy.
keep_policy() {
  [ ! -e "$STATE/policy-before" ] || return 1
  if devlab_cloud_root s3api get-bucket-policy --bucket "$BUCKET" --query Policy --output text >"$STATE/policy-now" 2>"$DIR/policy-error"; then
    [ -s "$STATE/policy-now" ] || return 1
  else
    [ "$(error_of policy)" = NoSuchBucketPolicy ] || return 1
  fi
  mv "$STATE/policy-now" "$STATE/policy-before"
}
# If PUBLIC_POLICY wasn't refused, the learner's own policy comes back, also when the check was killed in between.
policy_back() {
  local now
  rm -f "$STATE/policy-now"
  [ -f "$STATE/policy-before" ] || return 0
  if ! now=$(devlab_cloud_root s3api get-bucket-policy --bucket "$BUCKET" --query Policy --output text 2>"$DIR/back-error"); then
    [ "$(error_of back)" = NoSuchBucketPolicy ] || return 1
  elif [ -z "$now" ]; then
    return 1 # no answer; the learner's policy stays in its file for the next check
  fi
  if [[ $now == *"$BUCKET/devlab-check-none"* ]]; then
    if [ -s "$STATE/policy-before" ]; then
      DEVLAB_CLOUD_FILES=yes devlab_cloud_root s3api put-bucket-policy --bucket "$BUCKET" \
        --policy "file://$STATE/policy-before" >/dev/null 2>&1 || return 1
    else
      devlab_cloud_root s3api delete-bucket-policy --bucket "$BUCKET" >/dev/null 2>&1 || return 1
    fi
  fi
  rm -f "$STATE/policy-before"
}
bucket_as_before() {
  local rc=0
  policy_back || rc=1
  files_back || rc=1
  return "$rc"
}
cleanup() {
  local kind pid rc=0
  local -a pids=()
  wait
  go bucket_as_before
  pids+=($!)
  # What devlab_cloud_enforced has made, and the server.
  for kind in ec2 s3 iam; do
    go devlab_cloud_check_back "$kind"
    pids+=($!)
  done
  for pid in "${pids[@]}"; do wait "$pid" || rc=1; done
  return "$rc"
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
read -r OLD_ID OLD_SECRET 2>/dev/null <"$STATE/old-key"
NUMBER=$(sed -n '1s/.*number //p' "$ORIGINALS/$PAGE_FILE" 2>/dev/null)
if [ -z "${OLD_SECRET:-}" ] || [ -z "$NUMBER" ] || [ ! -s "$ORIGINALS/$LOST" ] || [ ! -s "$ORIGINALS/$CONTRACT" ]; then
  check "the check has its notes from the start of the lab" false
  info "They are gone, and without them nothing can be compared. Click Reset."
  finish
fi
DIR=$(devlab_cloud_temp folder) || exit 1
if ! devlab_cloud_root s3api head-bucket --bucket "$BUCKET" >/dev/null 2>"$DIR/head"; then
  case "$(devlab_cloud_error "$DIR/head")" in
    404)
      check "the bucket $BUCKET is there" false
      info "The bucket is gone, and all versions of its files with it. Only Reset brings them back."
      ;;
    403)
      check "the check can look into the bucket $BUCKET" false
      info "$DENIED"
      ;;
    *)
      check "the cloud answers" false
      info "$BROKEN"
      ;;
  esac
  finish
fi
if ! cleanup; then
  check "what an earlier check has left in the bucket is cleaned up" false
  if denied files back; then info "$DENIED"; else info "The emulator didn't answer. Check again in a moment."; fi
  finish
fi
trap 'cleanup || info "The check could not remove everything it has made (devlab-check-…). The next check does it first."; rm -rf "${DEVLAB_CLOUD_WORK:?}"' EXIT
trap 'exit 1' INT TERM HUP

# --- A new server from the template ---

NAME=devlab-check-$(devlab_cloud_random 5)
# The control of D86. It makes a user and a bucket of its own.
enforced() { devlab_cloud_enforced; echo $? >"$DIR/enforced"; }
go enforced

ask template ec2 describe-launch-template-versions --launch-template-name price-page
# For a template that isn't there AWS has an error, and the emulator an empty list.
case "$(of template '.LaunchTemplateVersions | length')" in
  "") if [[ "$(devlab_cloud_error "$DIR/template-error")" == InvalidLaunchTemplate* ]]; then TEMPLATE=no; else TEMPLATE=unknown; fi ;;
  0) TEMPLATE=no ;;
  *) TEMPLATE=yes ;;
esac
DEFAULT=$(of template '.LaunchTemplateVersions[] | select(.DefaultVersion) | .VersionNumber')
NEWEST=$(of template '[.LaunchTemplateVersions[].VersionNumber] | max')
IMAGE=$(of template '.LaunchTemplateVersions[] | select(.DefaultVersion) | .LaunchTemplateData.ImageId // empty' | plain 100)
OLD_DEFAULT=""
if [ "$DEFAULT" != "$NEWEST" ]; then
  OLD_DEFAULT=" The template's default is version $DEFAULT, and the newest is $NEWEST. If that is the good one: aws ec2 modify-launch-template --launch-template-name price-page --default-version $NEWEST"
fi

NEW="" NEW_ERROR=""
if [ "$TEMPLATE" = yes ] && [ "$IMAGE" = "$DEVLAB_CLOUD_AMI" ]; then
  # No version is asked for, so AWS takes the default one, as for everybody who doesn't say more.
  NEW=$(devlab_cloud_root ec2 run-instances --launch-template LaunchTemplateName=price-page --count 1 --tag-specifications \
    'ResourceType=instance,Tags=[{Key=devlab-check,Value=yes}]' 'ResourceType=volume,Tags=[{Key=devlab-check,Value=yes}]' \
    --query 'Instances[0].InstanceId' --output text 2>"$DIR/new-error")
  if [[ ! $NEW =~ ^i-[0-9a-f]+$ ]]; then
    NEW=""
    NEW_ERROR=$(devlab_cloud_error "$DIR/new-error")
  fi
fi
STARTED=$(devlab_cloud_uptime)

# --- The bucket, while the server starts ---

# A small file of the check, once under prices/ and once outside; the second one twice, for the versions. It ends in .csv, too:
# a role for "*.csv" would read it, because * goes over every / of a name.
TOP=$NAME.csv
echo "one $NAME" >"$DIR/one"
echo "two $NAME" >"$DIR/two"
# put <key> <file>: prints the version it has got. In a bucket without versions that is "None" or "null", so nothing is no answer.
put() {
  devlab_cloud_root s3api put-object --bucket "$BUCKET" --key "$1" --body "$DIR/$2" --query VersionId --output text 2>>"$DIR/put-error" |
    grep .
}
if ! put "prices/$NAME.csv" one >/dev/null || ! FIRST=$(put "$TOP" one) || ! SECOND=$(put "$TOP" two); then
  if denied put; then fail_all "$DENIED"; else fail_all "$BROKEN"; fi
fi

# get <file> <key> [version]: as the root, for `go`: the limit for the size stays in its own process.
get() {
  ulimit -f 10240
  devlab_cloud_root s3api get-object --bucket "$BUCKET" --key "$2" ${3:+--version-id "$3"} "$DIR/$1" >/dev/null 2>"$DIR/$1-error" &&
    [ -e "$DIR/$1" ]
  echo $? >"$DIR/$1-rc"
}

# open_link <link> <file>: opens it as everybody could who has it, and prints the status; what comes is in the file. The link goes
# through stdin and has been looked at before. Nothing but this VM's cloud can be reached, whatever is in the link.
open_link() {
  rm -f "$2"
  (
    ulimit -f 200
    curl -q -K - -g -s -m 10 --proto '=http' --max-redirs 0 --noproxy '*' --resolve localhost:4566:127.0.0.1 \
      --max-filesize 100000 -o "$2" -w '%{http_code}' <<<"url = \"$1\""
  ) 2>/dev/null || true
}

# The control of the learner's link: one of the check's own for 10 seconds gives the file, and then no more, while a new one does.
short_link() {
  local link first second third
  sign() { devlab_cloud_root s3 presign "s3://$BUCKET/prices/$NAME.csv" --expires-in "$1" 2>/dev/null; }
  link=$(sign 10)
  first=$(open_link "$link" "$DIR/short")
  sleep 11.5
  second=$(open_link "$link" "$DIR/short")
  third=$(open_link "$(sign 60)" "$DIR/short")
  echo "$first $second $third" >"$DIR/short-link"
}

old_key() {
  devlab_cloud_aws "$OLD_ID" "$OLD_SECRET" "" sts get-caller-identity >"$DIR/old-key" 2>"$DIR/old-key-error" && [ -s "$DIR/old-key" ]
  echo $? >"$DIR/old-key-rc"
}

go short_link
go old_key
go ask objects s3api list-objects-v2 --bucket "$BUCKET"
go ask versions s3api list-object-versions --bucket "$BUCKET"
go ask user-keys iam list-access-keys --user-name price-page
wait_for() { local file; for file in "$@"; do devlab_cloud_until 70 test -s "$DIR/$file-rc"; done; }
wait_for objects versions old-key user-keys
if denied objects versions; then fail_all "$DENIED"; fi
if ! came objects || ! came versions; then fail_all "$BROKEN"; fi # the lines about the bucket need both
go get lost "$LOST"
go get first "$TOP" "$FIRST"
go ask block-bucket s3api get-public-access-block --bucket "$BUCKET"
go ask block-account s3control get-public-access-block --account-id "$DEVLAB_CLOUD_ACCOUNT"
go ask status s3api get-bucket-policy-status --bucket "$BUCKET"
go ask versioning s3api get-bucket-versioning --bucket "$BUCKET"
wait_for lost first block-bucket block-account status versioning
if denied lost first block-bucket status versioning; then fail_all "$DENIED"; fi
if silent lost first block-bucket block-account status; then fail_all "$BROKEN"; fi

# What somebody without any key gets: "<status> <address, or -> <what>" per line. The first request without an answer is the last.
# ask_stranger <what> <address for the learner, or -> <curl arguments...>
ask_stranger() {
  local status
  status=$(devlab_cloud_http -g --path-as-is "${@:3}")
  echo "$status $2 $1" >>"$DIR/stranger"
  [ "$status" != 000 ]
}
# The names of the files are the learner's; jq writes them as an address has them. The lab's own files come first.
stranger() {
  local end path old
  end=$(($(devlab_cloud_uptime) + 60))
  ask_stranger "the list of its files" "$URL?list-type=2" "$URL?list-type=2" || return
  ask_stranger "the list of its old versions" "$URL?versions" "$URL?versions" || return
  ask_stranger "the right to write files" - -X PUT --data-binary x "$URL/$NAME-stranger" || return
  ask_stranger "the right to delete files" - -X DELETE "$URL/$NAME-none" || return
  old=$(of versions --arg key "$LOST" '[(.Versions // [])[] | select(.Key == $key and .VersionId != "null")][0].VersionId // empty' | plain 100)
  [ -z "$old" ] || ask_stranger "an old version of $LOST" "$URL/$LOST?versionId=$old" "$URL/$LOST?versionId=$old" || return
  while IFS= read -r path; do
    if [ "$(devlab_cloud_uptime)" -ge "$end" ]; then
      echo "000 - too slow: the other files aren't tried" >>"$DIR/stranger"
      return
    fi
    ask_stranger "$path" "$URL/$path" "$URL/$path" || return
  done < <(of objects '[(.Contents // [])[].Key]
    | sort_by(test("^(contracts/(karim|salima)-2027\\.txt|prices/2026-1[0-2]\\.csv)$") | not) | .[:60][] | split("/") | map(@uri) | join("/")')
}
stranger 9>&-

# --- The lines about the bucket ---

wait_for_control() { devlab_cloud_until 90 test -s "$DIR/enforced"; }
wait_for_control
if [ "$(cat "$DIR/enforced" 2>/dev/null)" != 0 ]; then fail_all "$BROKEN"; fi

# setting <name>: is this setting of the block on, for the bucket or for the whole account? yes, no, or unknown.
setting() {
  local file answer=no
  for file in block-bucket block-account; do
    if came "$file"; then
      if [ "$(of "$file" ".PublicAccessBlockConfiguration.$1")" = true ]; then
        echo yes
        return
      fi
    elif [ "$(error_of "$file")" != NoSuchPublicAccessBlockConfiguration ]; then
      answer=unknown
    fi
  done
  echo "$answer"
}

# A stranger. A bucket isn't closed because its files are gone, so the files of the beginning have to be there.
WHY="" NOTE=""
for file in prices/2026-10.csv "$PAGE_FILE" "$CONTRACT" "$OTHER_CONTRACT"; do
  if [ -z "$WHY" ] && [ "$(of objects --arg key "$file" '[(.Contents // [])[].Key] | any(. == $key)')" != true ]; then
    WHY="The file $file isn't in the bucket any more. A bucket isn't closed because its files are gone: bring it back. Its old version may still be there."
  fi
done
OPEN=""
read -r _ OPEN_AT OPEN < <(grep '^2' "$DIR/stranger" 2>/dev/null)
if [ -n "$OPEN" ]; then
  WHY="Somebody without any key still gets this: ${OPEN:0:200}."
  if [ "$OPEN_AT" != - ] && [ "${#OPEN_AT}" -lt 300 ]; then WHY+=" Try it yourself: curl -i '$OPEN_AT'."; fi
  WHY+=" Who lets him in? aws s3api get-bucket-policy --bucket $BUCKET. If it is only one file, it can also have an open door of its own: aws s3api get-object-acl --bucket $BUCKET --key FILE"
elif [ -z "$WHY" ] && { [ ! -s "$DIR/stranger" ] || grep -qv '^403 ' "$DIR/stranger"; }; then
  WHY=$BROKEN
elif [ -z "$WHY" ]; then
  # A policy can let in everybody and still have refused all that was tried: it wants a certain header, or it is only about writing
  # under prices/. So AWS is asked for its own opinion. RestrictPublicBuckets makes a public policy count for nothing,
  # but only for strangers: the account's own roles still get what it gives to everybody, and the lines about the role show that.
  if came status; then PUBLIC=$(of status .PolicyStatus.IsPublic); else PUBLIC=$(error_of status); fi
  case "$PUBLIC $(setting RestrictPublicBuckets)" in
    "false "* | "NoSuchBucketPolicy "*) ;;
    "true yes") NOTE="The policy for everybody is still on the bucket. For strangers it counts for nothing, but only as long as the block is on, and for the users and roles of this account it counts all the time. Better delete it: aws s3api delete-bucket-policy --bucket $BUCKET" ;;
    "true no") WHY="The check didn't get in, but the bucket's policy still has a door for everybody: AWS calls it public (aws s3api get-bucket-policy-status --bucket $BUCKET). Look for the \"Principal\" that is \"*\" with aws s3api get-bucket-policy, and take this part out." ;;
    *) WHY=$BROKEN ;;
  esac
fi
line "$M_STRANGER" "$WHY"
[ -z "$NOTE" ] || info "$NOTE"

# The block. Without it, the check doesn't put a public policy on the bucket: it would be taken. With it, it is tried.
# BLOCK_SAYS: AWS's answer named its reason. Then the same try shows below whether the role may change policies at all.
WHY="" BLOCK_SAYS=no
case "$(setting BlockPublicPolicy)" in
  yes)
    WHY=$BROKEN
    if ! keep_policy; then
      if denied policy; then WHY=$DENIED; fi
    elif devlab_cloud_root s3api put-bucket-policy --bucket "$BUCKET" --policy "$PUBLIC_POLICY" >/dev/null 2>"$DIR/public-error"; then
      policy_back || true # what is left, the end of the check tries again
    elif [ "$(error_of public)" = AccessDenied ]; then
      WHY=""
      if grep -qE 'BlockPublicPolicy|explicit deny' "$DIR/public-error"; then BLOCK_SAYS=yes; fi
    fi
    ;;
  no) WHY="Nothing stops the next one who puts a public policy on the bucket: Block Public Access is off, or it is on without BlockPublicPolicy. Switch on all four settings: aws s3api put-public-access-block" ;;
  *) WHY=$BROKEN ;;
esac
line "$M_BLOCK" "$WHY"

# The lost file.
WHY=""
# The ETag of a file that was uploaded in one piece is its MD5.
HAS_OLD=$(of versions --arg key "$LOST" --arg md5 "$(md5sum <"$ORIGINALS/$LOST" | cut -d' ' -f1)" \
  '[(.Versions // [])[] | select(.Key == $key and (.ETag | tostring | gsub("\""; "")) == $md5)] | length > 0')
if came lost; then
  if ! cmp -s "$DIR/lost" "$ORIGINALS/$LOST"; then
    WHY="There is a file $LOST, but it isn't the one that was deleted. The right one is an old version: aws s3api list-object-versions --bucket $BUCKET --prefix $LOST"
    if [ "$HAS_OLD" = false ]; then
      WHY="There is a file $LOST, but it isn't the one that was deleted, and that one's old version is gone for ever. Only Reset brings it back."
    fi
  fi
elif [ "$(error_of lost)" != NoSuchKey ]; then
  WHY=$BROKEN
elif [ "$HAS_OLD" = true ]; then
  WHY="$LOST still looks deleted, but its old version is there: aws s3api list-object-versions --bucket $BUCKET --prefix $LOST"
else
  WHY="$LOST is gone, and its old version, too. Whoever deletes a version deletes it for ever. Only Reset brings it back."
fi
line "$M_BACK" "$WHY"

# Versions.
WHY=""
BOTH=$(of versions --arg key "$TOP" --arg one "$FIRST" --arg two "$SECOND" '[(.Versions // [])[] | select(.Key == $key) | .VersionId]
  | length == 2 and $one != $two and all(.[]; . != "null") and (index($one) != null) and (index($two) != null)')
if [ "$BOTH" != true ] && [ "$(of versioning .Status)" = Enabled ]; then
  WHY=$BROKEN
elif [ "$BOTH" != true ]; then
  WHY="The check has written a file twice, and only the second one is left: the bucket doesn't keep versions now. aws s3api get-bucket-versioning shows it, put-bucket-versioning changes it."
elif ! came first || ! cmp -s "$DIR/first" "$DIR/one"; then
  WHY=$BROKEN
fi
line "$M_VERSIONS" "$WHY"

# --- The page of the new server ---

# page <until, in seconds since the boot>: what the page says inside the server, and "status=…" on the last line. It waits for this
# month's number; when the page answers without it, only 8 seconds more. The server is the learner's, so the limit in it is only a
# wish, and the one behind it counts.
page() {
  local text until=$1 answered="" now
  while :; do
    text=$(devlab_cloud_from "$NEW" 'curl -s -m 10 -w "\nstatus=%{http_code}\n" http://localhost:8080/ | tail -c 20000' 20 2>/dev/null | head -c 20000 | tr -d '\0')
    [[ $text != *"number $NUMBER"* ]] || break
    now=$(devlab_cloud_uptime)
    if [ -z "$answered" ] && [[ $text == *status=[1-9]* ]]; then
      answered=yes
      [ $((now + 8)) -ge "$until" ] || until=$((now + 8))
    fi
    [ "$now" -lt "$until" ] || break
    sleep 0.5
  done
  printf '%s\n' "$text"
}
# outside <address>: does the page show the prices to this VM, at the server's public address?
outside() {
  [[ $(exec 9>&-; curl -q -s -m 5 --noproxy '*' --proto '=http' "http://$1:8080/" 2>/dev/null | head -c 20000 | tr -d '\0') == *"number $NUMBER"* ]]
}

# Which role does the server have? From AWS's lists, not from the server.
PROFILE="" ROLE="" SERVER=no
if [ -n "$NEW" ]; then
  ask server ec2 describe-instances --instance-ids "$NEW"
  if came server && [ "$(of server '.Reservations[0].Instances[0].InstanceId')" = "$NEW" ]; then
    SERVER=yes
    PROFILE=$(of server '.Reservations[0].Instances[0].IamInstanceProfile.Arn // empty')
    PROFILE=${PROFILE##*/}
    [[ $PROFILE =~ ^[A-Za-z0-9_+=,.@-]*$ ]] || SERVER=no
  fi
fi
if [ -n "$PROFILE" ]; then
  ask profile iam get-instance-profile --instance-profile-name "$PROFILE"
  came profile || SERVER=no
  ROLE=$(of profile '.InstanceProfile.Roles[0].RoleName // empty')
  [[ $ROLE =~ ^[A-Za-z0-9_+=,.@-]*$ ]] || SERVER=no
fi

# Why there is no server, or it has no role; then the lines that need one are left out.
NO_ROLE=""
if [ "$TEMPLATE" = unknown ] || { [ "$TEMPLATE" = yes ] && [ "$IMAGE" = "$DEVLAB_CLOUD_AMI" ] && [ -z "$NEW$NEW_ERROR" ]; }; then
  NO_ROLE=$BROKEN
elif [ "$TEMPLATE" = no ]; then
  NO_ROLE="There is no launch template with the name price-page any more. Make it again, or click Reset."
elif [ "$IMAGE" != "$DEVLAB_CLOUD_AMI" ]; then
  NO_ROLE="The template has the image \"$IMAGE\". It has to be $DEVLAB_CLOUD_AMI.$OLD_DEFAULT"
elif [ -z "$NEW" ]; then
  NO_ROLE="AWS starts no server from the template: $NEW_ERROR. Try it: aws ec2 run-instances --launch-template LaunchTemplateName=price-page. Is there an instance profile with the name that the template says? aws iam list-instance-profiles"
elif [ "$SERVER" = no ]; then
  NO_ROLE=$BROKEN
fi
if [ -n "$NO_ROLE" ]; then
  line "$M_PAGE" "$NO_ROLE"
  later "what the role of a new server can do, and who may take it on. First a server has to start."
elif [ -z "$PROFILE" ]; then
  later "that $M_PAGE. First it needs a role: without one, a server has the root's keys here, and then the page proves nothing."
  line "$M_READ" "A new server has no role: the template says nothing about an instance profile (IamInstanceProfile).$OLD_DEFAULT"
  later "that $M_LIMIT; and that $M_TRUST. First there has to be a role."
elif [ -z "$ROLE" ]; then
  later "that $M_PAGE. First it needs a role."
  line "$M_READ" "The template names the instance profile $PROFILE, but no role is in it: aws iam add-role-to-instance-profile"
  later "that $M_LIMIT; and that $M_TRUST. First a role has to be in the profile."
else
  go ask role iam get-role --role-name "$ROLE"
  # Its keys, asked for as a program in the server does it.
  KEYS_SCRIPT='m=http://169.254.169.254/latest; t=$(curl -fsS -m 5 -X PUT $m/api/token -H "x-aws-ec2-metadata-token-ttl-seconds: 60") &&
    curl -fsS -m 5 -H "x-aws-ec2-metadata-token: $t" "$m/meta-data/iam/security-credentials/'$ROLE'" |
    jq -er "[.AccessKeyId, .SecretAccessKey, .Token] | join(\" \")"'
  SESSION=no KEY_ID="" KEY_SECRET="" KEY_TOKEN=""
  keys() {
    read -r KEY_ID KEY_SECRET KEY_TOKEN < <(exec 9>&-; devlab_cloud_from "$NEW" "$KEYS_SCRIPT" 15 2>/dev/null | head -c 4000 | tr -d '\0')
    [ -n "$KEY_TOKEN" ]
  }
  if devlab_cloud_until 30 keys && devlab_cloud_session role \
    "arn:aws:sts::$DEVLAB_CLOUD_ACCOUNT:assumed-role/$ROLE/$NEW" "$KEY_ID" "$KEY_SECRET" "$KEY_TOKEN"; then
    SESSION=yes
  fi
  # tries <file...>: waits for these answers. 1 when one of them is missing.
  tries() {
    local file
    for file in "$@"; do devlab_cloud_until 70 test -s "$DIR/$file"; done
    for file in "$@"; do [[ $(tried "$file") == [01] ]] || return 1; done
  }
  # Three at a time: each `aws` needs its own memory. Without an answer the rest isn't tried. What the role writes is cleaned up by
  # its name, and what it deletes has never been there. The public policy can't stay: the block has just refused it.
  role_tries() {
    go try may-page s3api get-object --bucket "$BUCKET" --key "$PAGE_FILE" "$DIR/role-1"
    go try may-new s3api get-object --bucket "$BUCKET" --key "prices/$NAME.csv" "$DIR/role-2"
    go try may-iam iam list-users
    tries may-page may-new may-iam || return
    go try may-contract s3api get-object --bucket "$BUCKET" --key "$CONTRACT" "$DIR/role-3"
    go try may-other s3api get-object --bucket "$BUCKET" --key "$OTHER_CONTRACT" "$DIR/role-4"
    go try may-top s3api get-object --bucket "$BUCKET" --key "$TOP" "$DIR/role-5"
    tries may-contract may-other may-top || return
    go try may-write s3api put-object --bucket "$BUCKET" --key "prices/$NAME-put.csv"
    go try may-write-contracts s3api put-object --bucket "$BUCKET" --key "contracts/$NAME-put.txt"
    go try may-write-top s3api put-object --bucket "$BUCKET" --key "$NAME-put"
    tries may-write may-write-contracts may-write-top || return
    go try may-delete s3api delete-object --bucket "$BUCKET" --key "prices/$NAME-none.csv"
    go try may-delete-contracts s3api delete-object --bucket "$BUCKET" --key "contracts/$NAME-none.txt"
    go try may-delete-top s3api delete-object --bucket "$BUCKET" --key "$NAME-none"
    tries may-delete may-delete-contracts may-delete-top || return
    go try may-list s3api list-objects-v2 --bucket "$BUCKET" --prefix contracts/
    go try may-see-policy s3api get-bucket-policy --bucket "$BUCKET"
    [ "$BLOCK_SAYS" = no ] || go try may-change-policy s3api put-bucket-policy --bucket "$BUCKET" --policy "$PUBLIC_POLICY"
    tries may-list may-see-policy
    [ "$BLOCK_SAYS" = no ] || tries may-change-policy
  }
  [ "$SESSION" = no ] || role_tries

  # The page, last: by now it had time to start.
  TEXT=$(exec 9>&-; page $((STARTED + 45)))
  # Asked again after the page: right after the start it had no address yet. And when AWS has stopped answering since the role was
  # tried, the page misses the list, too, and that isn't the learner's fault.
  ask server ec2 describe-instances --instance-ids "$NEW"
  WHY=""
  if ! came server; then
    WHY=$BROKEN
  elif [[ $TEXT == *"number $NUMBER"* ]]; then
    ADDRESS=$(of server '.Reservations[0].Instances[0].PublicIpAddress // empty')
    if ! devlab_cloud_ours "$ADDRESS"; then
      WHY="Inside the new server the page is right, but the server has no public address, so nobody gets there. Does the template say \"AssociatePublicIpAddress\": false?"
    elif ! devlab_cloud_until 15 outside "$ADDRESS"; then
      GROUPS_OF_NEW=$(of server '[.Reservations[0].Instances[0].SecurityGroups[].GroupName] | join(", ")' | plain 100)
      WHY="Inside the new server the page is right, but from outside nobody gets it. Its security groups: ${GROUPS_OF_NEW:-none}. Has the new version lost the group price-page? With --source-version 1 it keeps everything that you don't change."
      # Each visitor makes the page read the list again. So once more: does AWS still answer?
      ask still ec2 describe-instances --instance-ids "$NEW"
      came still || WHY=$BROKEN
    fi
  elif [[ $TEXT != *status=* || $(tried may-page) != [01] ]]; then
    WHY=$BROKEN # the question never ended in the server, or AWS doesn't answer the server's role
  elif [[ $TEXT == *status=[1-9]* ]]; then
    WHY="The page of a new server answers, but without this month's list ($PAGE_FILE, number $NUMBER).$OLD_DEFAULT"
    if [ -z "$OLD_DEFAULT" ]; then
      WHY+=" Start a server yourself, and look what it says: ssh ADDRESS s3get $BUCKET/$PAGE_FILE"
    fi
  else
    WHY="Inside a new server nothing answers on port 8080.$OLD_DEFAULT"
    [ -n "$OLD_DEFAULT" ] || WHY+=" Start one yourself, and look into its /var/log/cloud-init-output.log and /var/log/price-page.log."
  fi
  line "$M_PAGE" "$WHY"

  if [ "$SESSION" = no ]; then
    line "$M_READ" "$BROKEN"
    later "that $M_LIMIT."
  else
    WHY=""
    case "$(tried may-page) $(tried may-new)" in
      "1 1") { grep -qF "number $NUMBER" "$DIR/role-1" && cmp -s "$DIR/role-2" "$DIR/one"; } 2>/dev/null || WHY=$BROKEN ;;
      "0 0" | "0 1") WHY="The role $ROLE may not read $PAGE_FILE. It needs s3:GetObject on arn:aws:s3:::$BUCKET/prices/*" ;;
      "1 0") WHY="The role $ROLE reads $PAGE_FILE, but not every list under prices/. Next month the page shows another one. The resource for all of them: arn:aws:s3:::$BUCKET/prices/*" ;;
      *) WHY=$BROKEN ;;
    esac
    line "$M_READ" "$WHY"

    WHY=""
    CANT=("may-contract read $CONTRACT" "may-other read $OTHER_CONTRACT" "may-top read a file outside prices/"
      "may-write write files under prices/" "may-write-contracts write files under contracts/" "may-write-top write files outside prices/"
      "may-delete delete files under prices/" "may-delete-contracts delete files under contracts/" "may-delete-top delete files outside prices/"
      "may-list list the contracts (whoever wants to list prices/ needs a Condition with s3:prefix for it)" "may-iam list the users in IAM"
      "may-see-policy read the bucket's policy")
    if [ "$BLOCK_SAYS" = yes ]; then
      CANT+=("may-change-policy change the bucket's policy")
    else
      later "whether the role may change the bucket's policy. The check tries it only when the block refuses a public one."
    fi
    for entry in "${CANT[@]}"; do
      case "$(tried "${entry%% *}")" in
        0) ;;
        1)
          WHY="The role $ROLE may also ${entry#* }. The page doesn't need that. Where does it come from? aws iam list-role-policies, list-attached-role-policies, or the bucket's own policy"
          break
          ;;
        *) WHY=$BROKEN ;;
      esac
    done
    line "$M_LIMIT" "$WHY"
  fi

  # Whom the role lets in. Only read: the emulator gives a server the keys of its role without looking at this.
  # AWS reads the names of actions with * and ?, and without upper and lower case.
  wait_for role
  TRUST=$(of role '
    def list: if type == "array" then . else [.] end;
    def assume: ascii_downcase | test("^[a-z:*?]+$") and (gsub("[*]+"; ".*") | gsub("[?]"; ".") | . as $name | "sts:assumerole" | test("^" + $name + "$"));
    [.Role.AssumeRolePolicyDocument.Statement | list | .[] | select(.Effect == "Allow")] as $allow
    | ([$allow[] | select(any(.Action // "" | list | .[]; assume)) | .Principal
        | if type == "object" then .Service // [] | list | .[] else empty end] | any(. == "ec2.amazonaws.com")) as $servers
    | [$allow[] | .Principal | if type == "object" then to_entries[] | .key as $kind | .value | list | .[]
          | select($kind != "Service" or . != "ec2.amazonaws.com")
        else . // "everybody who is not in NotPrincipal" end]
    | "\($servers)=" + (map(tostring | gsub("[^A-Za-z0-9:/_+=,.@* -]"; "")) | unique | join(", "))')
  WHY=""
  case "$TRUST" in
    "true=") ;;
    *=*"everybody who is not"*) WHY="The trust policy of the role $ROLE has a NotPrincipal, and so it lets in everybody else. The role is for servers: ec2.amazonaws.com and nobody else." ;;
    *=\* | *=\*,* | *", *" | *", *,"*) WHY="The trust policy of the role $ROLE lets in everybody: its Principal is \"*\". The role is for servers: ec2.amazonaws.com and nobody else." ;;
    "true="*) WHY="The trust policy of the role $ROLE lets in somebody else, too: ${TRUST:5:300}. The role is for servers: ec2.amazonaws.com and nobody else." ;;
    "false="*) WHY="The trust policy of the role $ROLE doesn't let in servers (the service ec2.amazonaws.com). The emulator doesn't look at that, but on AWS the server would get no keys." ;;
    *) WHY=$BROKEN ;;
  esac
  line "$M_TRUST" "$WHY"
fi

# --- What is only read: the user data ---

# has_secret [known]: stdin has the old key, or something that looks like one. `test` is the root's key in this emulator. With
# "known", the old key itself doesn't count.
has_secret() {
  local text entry
  text=$(cat)
  for entry in "$OLD_ID" "$OLD_SECRET"; do
    [[ $text == *"$entry"* ]] || continue
    [ "${1:-}" = known ] || return 0
    text=${text//"$entry"/}
  done
  grep -qiE "secret_?access_?key[\"' ]*[:=][\"' ]*(test([^a-z0-9]|\$)|[a-z0-9/+]{16})|(^|[^a-z0-9])test:test([^a-z0-9]|\$)" <<<"$text" ||
    grep -qE '(^|[^A-Z0-9])(AKIA|ASIA)[A-Z0-9]{16}([^A-Z0-9]|$)' <<<"$text"
}
# look [known]: stdin is user data as AWS gives it, base64. 0: a key is in it, 1: none, 2: nobody can say. AWS takes 16 KB; what is
# more than 100 KB unpacked would take bash too long.
# The emulator and cloud-init unpack what is packed again (gzip, base64), so this does it too, layer by layer, as in 6.2. What a
# script puts together by itself, or gets from somewhere else, isn't seen here.
look() {
  local data=$DIR/layer text
  head -c 100001 >"$data"
  for _ in 1 2 3 4 5 6 7; do
    [ "$(stat -c %s "$data")" -le 100000 ] || return 2
    ! tr -d '\0' <"$data" | has_secret "${1:-}" || return 0
    if [ "$(head -c 2 "$data" | od -An -tx1 | tr -d ' ')" = 1f8b ]; then
      gzip -dc <"$data" 2>/dev/null | head -c 100001 >"$data.next"
    else
      text=$(tr -d ' \t\r\n\0' <"$data")
      # Base64 without its padding is taken as well.
      case $((${#text} % 4)) in 2) text+="==" ;; 3) text+="=" ;; esac
      [ -n "$text" ] || return 1
      base64 -d <<<"$text" >"$data.next" 2>/dev/null || return 1
    fi
    mv "$data.next" "$data"
  done
  return 2
}
if [ "$TEMPLATE" = unknown ] || { [ "$TEMPLATE" = yes ] && [ -z "$DEFAULT" ]; }; then
  line "$M_DATA" "$BROKEN"
elif [ "$TEMPLATE" = no ]; then
  later "that $M_DATA. First there has to be a template."
else
  # The default version is the one that new servers get. Whoever may read the template can read its other versions, too, so no other
  # key may be in them; the old one may, because M_KEY makes sure that it is dead.
  WHY=""
  for version in "$DEFAULT" $(of template '[.LaunchTemplateVersions[] | select(.DefaultVersion | not) | .VersionNumber] | sort | reverse | .[:10][]'); do
    known=known
    [ "$version" != "$DEFAULT" ] || known=""
    look $known < <(of template --arg version "$version" '.LaunchTemplateVersions[] | select(.VersionNumber | tostring == $version) | .LaunchTemplateData.UserData // empty')
    case "$?$known" in
      1*) ;;
      0) WHY="The user data of the template's default version ($version) still has a key in it. With a role the server needs none.$OLD_DEFAULT" ;;
      0known) WHY="Version $version of the template has another key in its user data, not the old one. Everybody who may read the template can read this version, too. Delete the version: aws ec2 delete-launch-template-versions --launch-template-name price-page --versions $version. And if the key is a real one, delete it as well." ;;
      *) WHY="The user data of version $version is packed so often, or is so big, that the check can't look into it. Give the script itself, as base64 once. An older version that you don't need can go: aws ec2 delete-launch-template-versions" ;;
    esac
    [ -z "$WHY" ] || break
  done
  line "$M_DATA" "$WHY"
fi

# --- The old key ---

# Asked twice: a key that lives may be refused everything by a policy, and then it looks like a dead one.
ACTIVE=""
if came user-keys; then
  ACTIVE=$(of user-keys '[.AccessKeyMetadata[] | select(.Status == "Active")] | length')
elif [ "$(error_of user-keys)" = NoSuchEntity ]; then
  ACTIVE=0
fi
if came old-key; then
  WHY="The key from ~/price-page/start.sh still works, and it has been in every server since. Delete it: aws iam list-access-keys --user-name price-page, then delete-access-key"
elif [[ $ACTIVE =~ ^[1-9] ]]; then
  WHY="The user price-page still has an active key. The servers have a role now, so nobody needs a key of this user. Delete it: aws iam list-access-keys --user-name price-page, then delete-access-key"
elif [ "$ACTIVE" = 0 ] && devlab_cloud_is_bad_key "$DIR/old-key-error"; then
  WHY=""
else
  WHY=$BROKEN
fi
line "$M_KEY" "$WHY"

# --- The link ---

# part <query> <name>: the value of one part of a link; empty when it isn't there exactly once.
part() {
  local all
  all=$(tr '&' '\n' <<<"$1" | grep -- "^$2=") || return 0
  [ "$(wc -l <<<"$all")" = 1 ] && echo "${all#*=}"
}
# decoded: stdin without its %-signs, also when they were made twice.
decoded() {
  local text
  read -r text
  for _ in 1 2 3; do text=$(printf '%b' "${text//%/\\x}"); done
  echo "$text"
}
# link_why: what is wrong with the link; nothing when it is right.
link_why() {
  local link query date seconds start now left key code error file name ok=yes
  local signed='^([A-Za-z0-9-]+=[A-Za-z0-9%._~-]*&)*[A-Za-z0-9-]+=[A-Za-z0-9%._~-]*$'
  local incomplete="The link in ~/link.txt isn't complete, or something was added to it. Make a new one, and write it into the file as it is."
  link=$(devlab_cloud_learner head -c 4000 "$LINK_FILE" | tr -d '\0\r' | sed -n '/[^[:space:]]/{s/^[[:space:]]*//;s/[[:space:]]*$//;p;q;}')
  if [ -z "$link" ]; then
    echo "There is no link in ~/link.txt, or you can't read this file. \"aws s3 presign\" makes one, and \"> ~/link.txt\" writes it into the file."
    return
  fi
  if [[ $link != "$DEVLAB_CLOUD_URL"/* ]]; then
    echo "The first line of ~/link.txt doesn't start with $DEVLAB_CLOUD_URL/. The check opens only links into the cloud of this VM. Write the link into the file as \"aws s3 presign\" prints it."
    return
  fi
  if [[ $link != *\?* ]]; then
    echo "In ~/link.txt is only the address of a file. Without a signature nobody gets it, now that the bucket is closed: aws s3 presign"
    return
  fi
  query=${link#*\?}
  if [ "${link%%\?*}" != "$URL/$CONTRACT" ]; then
    echo "The link in ~/link.txt is for another file. Karim needs $CONTRACT, and only that."
    return
  fi
  # Without a % in a name: X%2DAmz-Expires would be a second X-Amz-Expires for AWS, which the check doesn't see.
  [[ $query =~ $signed ]] || ok=no
  for name in Algorithm Credential Date Expires SignedHeaders Signature; do [ -n "$(part "$query" "X-Amz-$name")" ] || ok=no; done
  date=$(part "$query" X-Amz-Date) seconds=$(part "$query" X-Amz-Expires)
  if [[ $ok = no || ! $date =~ ^[0-9]{8}T[0-9]{6}Z$ || ! $seconds =~ ^[0-9]{1,7}$ ]] ||
    ! start=$(date -u -d "${date:0:4}-${date:4:2}-${date:6:2} ${date:9:2}:${date:11:2}:${date:13:2}" +%s 2>/dev/null); then
    echo "$incomplete"
    return
  fi
  key=$(part "$query" X-Amz-Credential | decoded)
  if [[ ${key%%/*} == test ]]; then
    echo "The link was signed with the root's key. Your own is enough: aws s3 presign, without anything about keys."
    return
  fi
  if [[ ! ${key%%/*} =~ ^[A-Z0-9]{16,128}$ ]]; then
    echo "$incomplete"
    return
  fi
  seconds=$((10#$seconds)) now=$(date +%s)
  # So a link could be made today that is good for next week. AWS allows some minutes, because clocks differ.
  if [ "$start" -gt $((now + 300)) ]; then
    echo "The link begins only in $(((start - now) / 60)) minutes: its date is in the future. Is somebody's clock wrong (date)? Make a new link."
    return
  fi
  left=$((start + seconds - now))
  if [ "$left" -le 0 ]; then
    echo "The link has ended. That is no mistake, it is what such a link is for. But Karim hasn't got his contract yet: make a new one, for 12 hours."
    return
  fi
  if [ "$left" -lt 1800 ]; then
    echo "The link ends in $((left / 60)) minutes. It should be good for 30 minutes more at least when you check. Make a new one, for 12 hours (--expires-in, in seconds)."
    return
  fi
  if [ "$seconds" -gt 43200 ]; then
    echo "The link is good for $((seconds / 3600)) hours. Everybody who gets hold of it can read the contract for so long. Make it for 12 hours, not more (--expires-in, in seconds)."
    return
  fi
  code=$(open_link "$link" "$DIR/linked")
  case "$code" in
    200)
      if ! cmp -s "$DIR/linked" "$ORIGINALS/$CONTRACT"; then
        echo "The link works, but what comes isn't Karim's contract any more: somebody has changed $CONTRACT. The right one is an old version."
        return
      fi
      ;;
    400 | 403)
      error=$(sed -n 's:.*<Code>\([A-Za-z0-9]*\)</Code>.*:\1:p' "$DIR/linked" 2>/dev/null | head -n 1)
      case "$error" in
        InvalidAccessKeyId | InvalidClientTokenId | ExpiredToken) echo "The key that has signed the link doesn't work any more, and then the link doesn't either. Make a new one, with your own key." ;;
        SignatureDoesNotMatch) echo "The signature isn't right: a part of the link is missing or was changed. Make a new one, and write it into the file as it is." ;;
        AuthorizationQueryParametersError) echo "$incomplete" ;;
        AccessDenied) echo "AWS refuses the link: whoever has signed it may not read $CONTRACT himself. A link can't do more than the one who signs it." ;;
        *) echo "$BROKEN" ;;
      esac
      return
      ;;
    404)
      echo "The link is good, but $CONTRACT isn't in the bucket any more."
      return
      ;;
    *)
      echo "$BROKEN"
      return
      ;;
  esac
  # The same signature for other files: AWS refuses that, so an answer would be the emulator's fault.
  for file in "$OTHER_CONTRACT" "$PAGE_FILE"; do
    if [ "$(open_link "$URL/$file?$query" "$DIR/linked")" != 403 ]; then
      echo "$BROKEN"
      return
    fi
  done
}
WHY=$(exec 9>&-; link_why)
if [ -z "$WHY" ]; then
  devlab_cloud_until 60 test -s "$DIR/short-link"
  [ "$(cat "$DIR/short-link" 2>/dev/null)" = "200 403 200" ] || WHY=$BROKEN
fi
line "$M_LINK" "$WHY"

end
