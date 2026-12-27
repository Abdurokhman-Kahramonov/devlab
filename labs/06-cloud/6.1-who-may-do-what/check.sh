#!/usr/bin/env bash
# Lab 6.1 check. Rights are tried, not read (D90): with the learner's own keys, with a session of `deployer`, and with a
# user of the check that may ask for every role. "Refused" counts only when the emulator proves at the same time that it
# refuses at all (devlab_cloud_enforced, D86), and refusals of the role only when the right way to it works.
#
# A code of the second factor works once. The check uses at most one of the learner's codes, the one of now, and waits for the
# next one if that was used already. It never sends a code of the future: the learner's own next code would be refused.
#
# Nothing here prints a key, a seed or a code. Keys and seeds are never on a command line, where everybody can read them.
# Codes are, but only in the call that uses them up.
# shellcheck source=/dev/null
source /opt/devlab/lib/check.sh
# shellcheck source=/dev/null
source /opt/devlab/lib/cloud.sh
cd / || exit 1

STATE=/var/lib/devlab/6.1-who-may-do-what
ACCOUNT=arn:aws:iam::$DEVLAB_CLOUD_ACCOUNT
SEED_FILE=/home/learner/.aws/mfa-seed
DIR=""
declare -A DEVLAB_CLOUD_KEYS # cloud.sh keeps the sessions there, by name

# --- Lines ---

# line <message> <0 or not> [reason]: PASS or FAIL, and why.
line() {
  if [ "$2" = 0 ]; then check "$1" true; else check "$1" false; fi
  if [ "$2" != 0 ] && [ -n "${3:-}" ]; then info "$3"; fi
}
later() { info "Not tested yet: $1"; }

BROKEN="The test itself didn't work: the emulator doesn't answer as it should. Check again in a moment. If it stays like this, click Reset."
# tested <message> <result> <reason when it is allowed>: a line about something that must be refused; the result is the one of
# devlab_cloud_refused: 0 refused, 1 allowed, 2 nobody knows.
tested() {
  case "$2" in
    0) line "$1" 0 ;;
    1) line "$1" 1 "$3" ;;
    *) line "$1" 1 "$BROKEN" ;;
  esac
}

# try <file> <who> <aws arguments...>: devlab_cloud_refused in the background, its answer in the file. `wait` afterwards.
try() {
  local file=$DIR/$1
  shift
  { devlab_cloud_refused "$@"; echo $? >"$file"; } 9>&- &
}
# worst <file...>: 1 when one was allowed, else 2 when one is unknown, else 0.
worst() {
  local file answer rc=0
  for file in "$@"; do
    answer=$(cat "$DIR/$file" 2>/dev/null)
    case "$answer" in 0) ;; 1) echo 1; return ;; *) rc=2 ;; esac
  done
  echo "$rc"
}

# --- Cleaning up ---

# The check's files in Acme's buckets, with all their versions; users, roles and buckets are devlab_cloud_check_back's.
files_back() {
  local bucket
  for bucket in reports salaries releases; do bucket_back "$bucket" 9>&- & done
  wait
}
bucket_back() {
  local bucket=$1 version key
  while read -r version key; do
    [ -n "$key" ] || continue
    devlab_cloud_root s3api delete-object --bucket "$bucket" --key "$key" --version-id "$version" >/dev/null 2>&1
  done < <(devlab_cloud_root s3api list-object-versions --bucket "$bucket" --output json 2>/dev/null |
    jq -r '((.Versions // []) + (.DeleteMarkers // []))[] | select(.Key | contains("devlab-check-")) | "\(.VersionId) \(.Key)"')
}
cleanup() {
  wait
  files_back
  devlab_cloud_check_back iam s3
}

# --- Codes ---

# code <file with a seed>: the code of now.
code() { oathtool --totp -b - <"$1" 2>/dev/null; }
next_code() { sleep $((31 - $(date +%s) % 30)) 9>&-; }

# with_code <name> <who> <device> <file with a seed>: keeps a session as <name>, with keys that were made with a code.
# 1: the code is refused, also a fresh one; 2: this device isn't the user's, or isn't switched on; 3: something else.
# get-session-token and not assume-role: of a wrong code and of a role that refuses, the emulator's assume-role says the same.
with_code() {
  local name=$1 who=$2 device=$3 seed=$4 keys error=$DIR/code-error attempt
  unset "DEVLAB_CLOUD_KEYS[$name]"
  for attempt in 1 2; do
    if keys=$(devlab_cloud_as "$who" sts get-session-token --serial-number "$device" --token-code "$(code "$seed")" \
      --query 'Credentials.[AccessKeyId,SecretAccessKey,SessionToken]' --output text 2>"$error"); then
      DEVLAB_CLOUD_KEYS[$name]=${keys//$'\t'/ }
      return 0
    fi
    if grep -q 'invalid MFA one time pass code' "$error"; then
      [ "$attempt" = 2 ] && return 1
      next_code
    elif grep -q 'verify your MFA serial number' "$error"; then
      return 2
    else
      return 3
    fi
  done
}

# trust_of_reader <role>: whom the role's trust policy lets in. 0: only the user reader; 1: somebody else, too, who is then in
# OTHER; 2: nobody knows. Read and not tried: the check has no keys of the learner's other users.
trust_of_reader() {
  # The answer starts with "=", so that no answer isn't taken for "nobody else". Of a name only what an ARN can have, on one line.
  OTHER=$(devlab_cloud_root iam get-role --role-name "$1" --output json 2>/dev/null | jq -r --arg reader "$ACCOUNT:user/reader" '
    def list: if type == "array" then . else [.] end;
    [.Role.AssumeRolePolicyDocument.Statement | list | .[] | select(.Effect == "Allow") | .Principal
      | if type == "object" then to_entries[] | .key as $kind | .value | list | .[] | select($kind != "AWS" or . != $reader)
        else . // "everybody who is not in NotPrincipal" end]
    | "=" + (map(tostring | gsub("[^A-Za-z0-9:/_+=,.@* -]"; "")) | unique | join(", "))' 2>/dev/null)
  case "$OTHER" in "=") return 0 ;; "="*) OTHER=${OTHER:1:300} ;; *) return 2 ;; esac
  return 1
}

# --- Is the cloud there? ---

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
trap 'cleanup || info "The check could not remove everything it has made (devlab-check-…). The next check does it first."; rm -rf "${DEVLAB_CLOUD_WORK:?}"' EXIT
trap 'exit 1' INT TERM HUP

for bucket in reports salaries releases; do
  if ! devlab_cloud_root s3api head-bucket --bucket "$bucket" >/dev/null 2>&1; then
    check "the buckets reports, salaries and releases are there" false
    info "The bucket $bucket is gone. Click Reset to get it back."
    finish
  fi
done

NAME=devlab-check-$(devlab_cloud_random 5)
WORD=$(devlab_cloud_random 8)
echo "$WORD" >"$DIR/word"
# The second one is for the try to delete.
devlab_cloud_root s3 cp --quiet "$DIR/word" "s3://reports/monthly/$NAME" >/dev/null 2>&1 &&
  devlab_cloud_root s3 cp --quiet "$DIR/word" "s3://reports/monthly/$NAME-x" >/dev/null 2>&1 &&
  devlab_cloud_root s3 cp --quiet "$DIR/word" "s3://salaries/$NAME" >/dev/null 2>&1 &&
  devlab_cloud_root s3 cp --quiet "$DIR/word" "s3://releases/shop/$NAME" >/dev/null 2>&1 || BROKEN_FILES=yes
# Somebody whose rights the check tries to change. The policy allows nothing: there is no such bucket.
VICTIM=$NAME-t
NOTHING='{"Version":"2012-10-17","Statement":[{"Effect":"Allow","Action":"s3:GetObject","Resource":"arn:aws:s3:::devlab-check-none/*"}]}'
devlab_cloud_root iam create-user --user-name "$VICTIM" >/dev/null 2>&1 || BROKEN_FILES=yes
ENFORCED=yes
if [ -n "${BROKEN_FILES:-}" ] || ! devlab_cloud_enforced; then ENFORCED=no; fi

# --- The user ---

M_KEYS="the profile reader has the keys of the user reader, and this user is in the group readers"
M_READ="reader can list and read the reports"
M_WRITE="reader can't write or delete in reports"
M_SALARIES="reader can't look into salaries"
M_RELEASES="without the role, reader can neither read nor write in releases"
M_IAM="reader can't change any rights"
M_GROUP="another user in the group readers can list and read the reports, too"
M_DEVICE="reader has a second factor, its seed is in ~/.aws/mfa-seed for you alone, and the profile deployer uses it"
M_NOCODE="without a code, reader can't take on deployer"
M_DEPLOY="with a code, deployer can put a file under shop/ into releases"
M_LIMITS="deployer can put files nowhere else, can't look into salaries and can't change any rights"
M_OTHERS="no other user can take on deployer"
M_LEAKED="the leaked key is refused"

if [ "$ENFORCED" = no ]; then
  # Without rules, whatever is tried would be allowed, or refused for a wrong reason. So no line may pass.
  for message in "$M_KEYS" "$M_READ" "$M_WRITE" "$M_SALARIES" "$M_RELEASES" "$M_IAM" "$M_GROUP" "$M_DEVICE" "$M_NOCODE" \
    "$M_DEPLOY" "$M_LIMITS" "$M_OTHERS" "$M_LEAKED"; do
    check "$message" false
  done
  info "The test itself didn't work: the emulator doesn't refuse what it must refuse, so nothing can be said about your rights. Check again; if it stays like this, click Reset."
else
  READER=no
  if devlab_cloud_login reader "$ACCOUNT:user/reader"; then
    READER=yes
    GROUPS_OF=$(devlab_cloud_names_of iam list-groups-for-user --user-name reader --query 'Groups[].GroupName')
    if grep -qx readers <<<"$GROUPS_OF"; then
      line "$M_KEYS" 0
    else
      line "$M_KEYS" 1 "The keys are right, but the user reader isn't in the group readers: aws --profile root iam list-groups-for-user --user-name reader"
    fi
  else
    WHY=${DEVLAB_CLOUD_WHY^}
    case "$WHY" in
      *"the root's") WHY="$WHY. Make a key for the user reader (create-access-key), and put that one into the profile." ;;
      *"somebody else") WHY="$WHY. Who? aws --profile reader sts get-caller-identity" ;;
      *"accept the keys of reader") WHY="$WHY. Is there a mistake in the profile, or is the key switched off? aws --profile root iam list-access-keys --user-name reader" ;;
      *) WHY="$WHY." ;;
    esac
    line "$M_KEYS" 1 "$WHY"
  fi

  if [ "$READER" = no ]; then
    later "what reader can do, and the role. That needs the profile reader."
  else
    LISTED=no
    if devlab_cloud_as reader s3 ls s3://reports/monthly/ 2>/dev/null | grep "$NAME" >/dev/null; then LISTED=yes; fi
    GOT=$(devlab_cloud_as reader s3 cp "s3://reports/monthly/$NAME" - 2>/dev/null)
    try write reader s3api put-object --bucket reports --key "monthly/$NAME-w"
    try delete reader s3api delete-object --bucket reports --key "monthly/$NAME-x"
    try look reader s3api get-object --bucket salaries --key "$NAME" /dev/null
    wait
    try list reader s3api list-objects-v2 --bucket salaries
    try release reader s3api put-object --bucket releases --key "shop/$NAME-r"
    try rights reader iam create-user --user-name "$NAME-u"
    wait
    try look3 reader s3api get-object --bucket releases --key "shop/$NAME" /dev/null
    try list3 reader s3api list-objects-v2 --bucket releases
    try policy reader iam put-user-policy --user-name "$VICTIM" --policy-name reader --policy-document "$NOTHING"
    wait
    if [ "$LISTED" = yes ] && [ "$GOT" = "$WORD" ]; then
      line "$M_READ" 0
    elif [ "$LISTED" = yes ]; then
      line "$M_READ" 1 "reader can list the bucket, but not read a file: that is the right s3:GetObject on arn:aws:s3:::reports/*"
    elif [ "$GOT" = "$WORD" ]; then
      line "$M_READ" 1 "reader can read a file, but not list the bucket: that is the right s3:ListBucket on arn:aws:s3:::reports (without /*)"
    else
      line "$M_READ" 1 "reader can neither list nor read. Has the group readers a policy, and does it name the bucket reports?"
    fi
    tested "$M_WRITE" "$(worst write delete)" "The check could write or delete a file there with reader's key. For reading, s3:ListBucket and s3:GetObject are enough."
    tested "$M_SALARIES" "$(worst look list)" "reader can list or read the bucket salaries. Look at Resource in the policies of the user and of its groups."
    if [ "$(worst release)" = 1 ]; then
      WHY="The right to write into releases must belong only to the role, not to the user or its groups."
    else
      WHY="reader can list or read the bucket releases. The group may read reports and nothing else."
    fi
    tested "$M_RELEASES" "$(worst release look3 list3)" "$WHY"
    tested "$M_IAM" "$(worst rights policy)" "The check could make a new user with reader's key, or give a user a policy. Who may do that gets every other right, too."
  fi

  # The check's own user: may ask for every role, has a second factor, and is in the group for a moment.
  OWN=no
  devlab_cloud_root iam create-user --user-name "$NAME" >/dev/null 2>&1 &&
    devlab_cloud_root iam put-user-policy --user-name "$NAME" --policy-name roles --policy-document \
      '{"Version":"2012-10-17","Statement":[{"Effect":"Allow","Action":"sts:AssumeRole","Resource":"*"}]}' >/dev/null 2>&1 &&
    KEYS=$(devlab_cloud_root iam create-access-key --user-name "$NAME" --query 'AccessKey.[AccessKeyId,SecretAccessKey]' \
      --output text 2>/dev/null) && read -r KEY_ID SECRET <<<"$KEYS" &&
    devlab_cloud_session own "$ACCOUNT:user/$NAME" "$KEY_ID" "$SECRET" && OWN=yes

  if [ "$OWN" = no ]; then
    line "$M_GROUP" 1 "$BROKEN"
  elif ! devlab_cloud_root iam get-group --group-name readers >/dev/null 2>&1; then
    line "$M_GROUP" 1 "There is no group readers yet."
  elif ! devlab_cloud_root iam add-user-to-group --group-name readers --user-name "$NAME" >/dev/null 2>&1; then
    line "$M_GROUP" 1 "$BROKEN"
  elif devlab_cloud_as own s3 ls s3://reports/monthly/ 2>/dev/null | grep "$NAME" >/dev/null &&
    [ "$(devlab_cloud_as own s3 cp "s3://reports/monthly/$NAME" - 2>/dev/null)" = "$WORD" ]; then
    line "$M_GROUP" 0
  elif [ "$READER" = yes ] && { [ "$GOT" != "$WORD" ] || [ "$LISTED" = no ]; }; then
    line "$M_GROUP" 1 "The check put a user of its own into the group, and this user couldn't list and read the reports, as reader couldn't."
  else
    line "$M_GROUP" 1 "The check put a user of its own into the group, and this user couldn't list and read the reports. Give both rights to the group, not to the user reader."
  fi
  devlab_cloud_root iam remove-user-from-group --group-name readers --user-name "$NAME" >/dev/null 2>&1

  # --- The role ---

  ROLE=$ACCOUNT:role/deployer
  ROLE_THERE=yes
  devlab_cloud_root iam get-role --role-name deployer >/dev/null 2>&1 || ROLE_THERE=no
  DEPLOYER=no WITH_CODE=no

  if [ "$READER" = yes ]; then
    DEVICE=$(devlab_cloud_names_of iam list-mfa-devices --user-name reader --query 'MFADevices[].SerialNumber')
    # The learner's file is read as the learner: it could be a link to a file of root's.
    SEED=$(devlab_cloud_learner head -c 400 "$SEED_FILE" | tr -d '[:space:]')
    MODE=$(devlab_cloud_learner stat -L -c %a "$SEED_FILE")
    P_ROLE=$(devlab_cloud_profile deployer role_arn)
    P_SOURCE=$(devlab_cloud_profile deployer source_profile)
    P_DEVICE=$(devlab_cloud_profile deployer mfa_serial)
    WHY=""
    if [ -z "$DEVICE" ]; then
      WHY="No MFA device is switched on for reader. After create-virtual-mfa-device comes enable-mfa-device, with two codes."
    elif [ -z "$SEED" ]; then
      WHY="There is no seed in ~/.aws/mfa-seed, or you can't read it. create-virtual-mfa-device writes it with --outfile and --bootstrap-method Base32StringSeed."
    elif [[ ! $SEED =~ ^[A-Z2-7]{16,200}=*$ ]]; then
      WHY="What is in ~/.aws/mfa-seed is no seed: it has only capital letters and the digits 2 to 7. (With --bootstrap-method QRCodePNG you get a picture.)"
    else
      (umask 077 && printf '%s' "$SEED" >"$DIR/seed")
      # One device, or the one of the profile when there are several.
      USED=$(head -n 1 <<<"$DEVICE")
      if grep -qxF -- "$P_DEVICE" <<<"$DEVICE"; then USED=$P_DEVICE; fi
      with_code session reader "$USED" "$DIR/seed"
      case $? in
        0) WITH_CODE=yes ;;
        1) WHY="AWS doesn't accept the codes of the seed in ~/.aws/mfa-seed. Is it the seed of an older device? And is the clock of this VM right (date)?" ;;
        *) WHY=$BROKEN ;;
      esac
      if [ -z "$WHY" ]; then
        if [[ ! $MODE =~ 00$ ]]; then
          WHY="Others on this VM can read ~/.aws/mfa-seed: chmod 600 ~/.aws/mfa-seed"
        elif [ "$P_ROLE" != "$ROLE" ]; then
          WHY="The profile deployer doesn't name the role: aws configure set role_arn $ROLE --profile deployer"
        elif [ "$P_SOURCE" != reader ]; then
          WHY="The profile deployer doesn't say whose key asks for the role: aws configure set source_profile reader --profile deployer"
        elif ! grep -qxF -- "$P_DEVICE" <<<"$DEVICE"; then
          WHY="The profile deployer doesn't name the MFA device of reader (mfa_serial). This shows it: aws --profile root iam list-mfa-devices --user-name reader"
        fi
      fi
    fi
    if [ -z "$WHY" ]; then line "$M_DEVICE" 0; else line "$M_DEVICE" 1 "$WHY"; fi

    if [ "$ROLE_THERE" = no ]; then
      line "$M_DEPLOY" 1 "There is no role deployer yet."
      later "who can take on deployer, and what it can do."
    else
      devlab_cloud_refused reader sts assume-role --role-arn "$ROLE" --role-session-name devlab-check
      NOCODE=$?
      if [ "$WITH_CODE" = yes ]; then
        if KEYS=$(devlab_cloud_as session sts assume-role --role-arn "$ROLE" --role-session-name devlab-check \
          --query 'Credentials.[AccessKeyId,SecretAccessKey,SessionToken]' --output text 2>/dev/null); then
          # shellcheck disable=SC2034 # cloud.sh reads it
          DEVLAB_CLOUD_KEYS[deployer]=${KEYS//$'\t'/ }
          DEPLOYER=yes
        fi
      fi
      if [ "$NOCODE" = 1 ]; then
        line "$M_NOCODE" 1 "reader got the role with the key alone. The trust policy needs the condition aws:MultiFactorAuthPresent."
      elif [ "$NOCODE" = 2 ]; then
        line "$M_NOCODE" 1 "$BROKEN"
      elif [ "$DEPLOYER" = yes ]; then
        line "$M_NOCODE" 0
      else
        # Refused, but perhaps to everybody, also with a code.
        later "that $M_NOCODE. First it has to work with one."
      fi

      if [ "$DEPLOYER" = yes ]; then
        try put deployer s3api put-object --bucket releases --key "shop/$NAME-d"
        try look2 deployer s3api get-object --bucket salaries --key "$NAME" /dev/null
        try list2 deployer s3api list-objects-v2 --bucket salaries
        try rights2 deployer iam create-user --user-name "$NAME-v"
        wait
        try policy2 deployer iam put-user-policy --user-name "$VICTIM" --policy-name deployer --policy-document "$NOTHING"
        try put2 deployer s3api put-object --bucket releases --key "$NAME-o"
        try put3 deployer s3api put-object --bucket reports --key "monthly/$NAME-p"
        try put4 deployer s3api put-object --bucket salaries --key "$NAME-q"
        wait
        case "$(cat "$DIR/put")" in
          1) line "$M_DEPLOY" 0 ;;
          0) line "$M_DEPLOY" 1 "The role can be taken on, but s3:PutObject on arn:aws:s3:::releases/shop/* is missing in its own policy: aws --profile root iam list-role-policies --role-name deployer" ;;
          *) line "$M_DEPLOY" 1 "$BROKEN" ;;
        esac
        if [ "$(worst look2 list2 rights2 policy2)" = 1 ]; then
          WHY="deployer can look into salaries, make users or change their policies. It needs only s3:PutObject on arn:aws:s3:::releases/shop/*"
        else
          WHY="deployer can also put files outside shop/, or into other buckets. Look at Resource: only arn:aws:s3:::releases/shop/*"
        fi
        tested "$M_LIMITS" "$(worst look2 list2 rights2 policy2 put2 put3 put4)" "$WHY"
      elif [ "$WITH_CODE" = yes ]; then
        line "$M_DEPLOY" 1 "The code was right, but the role refuses reader. Does its trust policy name $ACCOUNT:user/reader? aws --profile root iam get-role --role-name deployer"
        later "what deployer can do."
      else
        later "what deployer can do with a code. First the second factor has to work."
      fi
    fi
  fi

  # The check's user gives a right code of a device of its own. Only the role's own trust policy can refuse it then. The
  # counterpart: at the same moment it takes on a role of the check with the same condition. That says nothing about a
  # user whom the trust policy names beside reader, so it is read as well.
  if [ "$ROLE_THERE" = yes ] && [ "$OWN" = no ]; then
    line "$M_OTHERS" 1 "$BROKEN"
  elif [ "$ROLE_THERE" = yes ]; then
    OTHERS=2
    TRUST='{"Version":"2012-10-17","Statement":[{"Effect":"Allow","Principal":{"AWS":"'$ACCOUNT:user/$NAME'"},"Action":"sts:AssumeRole","Condition":{"Bool":{"aws:MultiFactorAuthPresent":"true"}}}]}'
    if devlab_cloud_root iam create-virtual-mfa-device --virtual-mfa-device-name "$NAME" --outfile "$DIR/own-seed" \
      --bootstrap-method Base32StringSeed >/dev/null 2>&1 &&
      devlab_cloud_root iam enable-mfa-device --user-name "$NAME" --serial-number "$ACCOUNT:mfa/$NAME" \
        --authentication-code1 "$(oathtool --totp -b -N '30 seconds ago' - <"$DIR/own-seed")" \
        --authentication-code2 "$(code "$DIR/own-seed")" >/dev/null 2>&1 &&
      devlab_cloud_root iam create-role --role-name "$NAME" --assume-role-policy-document "$TRUST" >/dev/null 2>&1 &&
      with_code own-session own "$ACCOUNT:mfa/$NAME" "$DIR/own-seed"; then
      try others own-session sts assume-role --role-arn "$ROLE" --role-session-name devlab-check
      try control own-session sts assume-role --role-arn "$ACCOUNT:role/$NAME" --role-session-name devlab-check
      wait
      if [ "$(cat "$DIR/control")" = 1 ]; then OTHERS=$(cat "$DIR/others"); fi
    fi
    if [ "$OTHERS" = 0 ] && [ "$DEPLOYER" = no ]; then
      later "that $M_OTHERS. First reader has to get it."
    elif [ "$OTHERS" = 0 ]; then
      trust_of_reader deployer
      tested "$M_OTHERS" $? "The trust policy must name one user, $ACCOUNT:user/reader. This one also names: $OTHER"
    else
      tested "$M_OTHERS" "$OTHERS" "A user of the check could take on deployer. The trust policy must name one user, $ACCOUNT:user/reader. \"$ACCOUNT:root\" and \"*\" mean many."
    fi
  fi

  # --- The leaked key ---

  if ! read -r KEY_ID SECRET <"$STATE/leaked" 2>/dev/null; then
    line "$M_LEAKED" 1 "The check has lost its note of the leaked key. Click Reset."
  elif devlab_cloud_aws "$KEY_ID" "$SECRET" "" sts get-caller-identity >/dev/null 2>"$DIR/leaked-error"; then
    line "$M_LEAKED" 1 "The key in ~/leak/found-in-public.env still works. Switch it off (update-access-key) or delete it (delete-access-key)."
  elif devlab_cloud_is_bad_key "$DIR/leaked-error"; then
    line "$M_LEAKED" 0
  else
    line "$M_LEAKED" 1 "$BROKEN"
  fi
fi

# --- What is only read ---

LEFT=unknown
if KEYS=$(devlab_cloud_root iam list-access-keys --user-name ci-old \
  --query "length(AccessKeyMetadata[?Status=='Active'])" --output text 2>"$DIR/old-error"); then
  LEFT=$KEYS
elif [ "$(devlab_cloud_error "$DIR/old-error")" = NoSuchEntity ]; then
  LEFT=0
fi
if [ "$LEFT" = unknown ]; then
  line "ci-old has no active key" 1 "$BROKEN"
else
  line "ci-old has no active key" "$LEFT" "Keys of ci-old that still work: $LEFT. A user can have two: aws --profile root iam list-access-keys --user-name ci-old"
fi

# Users with a policy that allows everything on everything, of their own or through a group.
# shellcheck disable=SC2016 # jq's variables
ALMIGHTY='
def list: if type == "array" then . else [.] end;
def everything: (.Statement | list) | any(.Effect == "Allow"
  and ((.Action // []) | list | any(. == "*" or . == "*:*")) and ((.Resource // []) | list | any(. == "*")));
(reduce .Policies[] as $p ({}; .[$p.Arn] = ($p.PolicyVersionList | map(select(.IsDefaultVersion)) | .[0].Document))) as $own
| def strong: ((.UserPolicyList // .GroupPolicyList // []) | any(.PolicyDocument | everything))
    or ((.AttachedManagedPolicies // []) | any(.PolicyArn as $a | $a == "arn:aws:iam::aws:policy/AdministratorAccess"
      or ($own[$a] != null and ($own[$a] | everything))));
  ([.GroupDetailList[] | select(strong) | .GroupName]) as $groups
| .UserDetailList[] | select(strong or ((.GroupList // []) | any(IN($groups[])))) | .UserName'
if ADMINS=$(devlab_cloud_root iam get-account-authorization-details --filter User Group LocalManagedPolicy --output json \
  2>/dev/null | jq -r "$ALMIGHTY" 2>/dev/null; [ "${PIPESTATUS[*]}" = "0 0" ]); then
  ADMINS=$(grep -v '^devlab-check-' <<<"$ADMINS" | paste -sd ' ' -)
  if [ -z "$ADMINS" ]; then
    line "no user may do everything" 0
  else
    line "no user may do everything" 1 "These users have all rights: ${ADMINS:0:300}. Look at their policies (list-attached-user-policies, list-user-policies) and at their groups."
  fi
else
  line "no user may do everything" 1 "$BROKEN"
fi

finish
