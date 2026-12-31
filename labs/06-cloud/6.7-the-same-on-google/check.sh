#!/usr/bin/env bash
# Lab 6.7 check. Two halves:
#   1. The code. OpenTofu runs on code that the learner has written, so never as root and never in the learner's folder: `learner`
#      himself copies ~/shop-google and plans in the copy (devlab_cloud_code), as in 6.5. An empty plan says nothing about things that
#      were made by hand, so the parts are looked up in the state, too.
#   2. The cloud. The check asks floci-gcp for the same file as price-reader, as a stranger and as somebody else. First it proves with an
#      account and a bucket of its own that the emulator lets the right one in and refuses the others at this moment (`control`).
#
# What floci-gcp doesn't guard (plan M13) is a tool here and never a proof: anybody gets a token for any account, so the check asks for
# tokens in this way; and outside buckets a request without a token may do everything, so no line says "refused" about anything but buckets.
# `public_access_prevention` has no effect there, and no line reads it. What is only read says "as written".
#
# All requests of the check go to localhost:4588, with --proto and --noproxy; the address of Cloud Run is pinned to 127.0.0.1 (--resolve).
# Tofu runs in a scope that stops direct connections out of this VM (LIMITS below); that is no wall against code that wants out.
# Tokens go to curl through stdin, and never into a message.
# What the check makes is named devlab-check-..., and `back` takes it away: at the end, and at the beginning of the next check.
# What nobody answers is unknown, and nothing unknown passes.
# shellcheck disable=SC2016 # a $ in single quotes belongs to jq, or to the shell of the learner
# shellcheck source=/dev/null
source /opt/devlab/lib/check.sh
# shellcheck source=/dev/null
source /opt/devlab/lib/cloud.sh
cd / || exit 1

NOTES=/var/lib/devlab/6.7-the-same-on-google
DIR=""
ADMIN=""
HANGS=0
JSON=(-H 'content-type: application/json')
# Why a line can't be tested. When the learner has locked deployer out, it is that.
BROKEN=$DEVLAB_CLOUD_BROKEN
# The emulator that has to answer when a line gives a reason (devlab_cloud_line). Here it is the one of Google.
# shellcheck disable=SC2034
DEVLAB_CLOUD_ALIVE=devlab_gcp_services_ok

M_PLAN="in a copy of ~/shop-google, tofu plan says \"No changes\""
M_STATE="the bucket, the file, the account, its right and the service are in the state, none was made by hand"
M_READ="price-reader can read the price list, and it is the one from ~/shop-google"
M_WRITE="price-reader can only read in this bucket: writing is refused"
M_OTHER="price-reader can't read other buckets"
M_STRANGER="nobody else can read the price list: no stranger, and no other account"
M_PROJECT="price-reader has no role in the whole project"
M_RUN="the service shop answers at its address, with the word from ~/shop-google/VERSION"
M_AS="shop runs as price-reader (as written)"

# --- Asking the cloud ---

# http <file> <token, or "" for a stranger> <curl arguments...>: one request. STATUS is 000 without an answer; the text is in $DIR/<file>,
# 2 MB at most. When three requests got no answer in time, the emulator hangs, and the others aren't waited for.
http() {
  local file=$DIR/$1 token=$2 rc
  shift 2
  STATUS=000
  rm -f "$file"
  [ "$HANGS" -lt 3 ] || return 0
  STATUS=$(
    exec 9>&-
    ulimit -f 2048
    curl -q -g -s -m 5 --proto '=http' --noproxy '*' -K - -o "$file" -w '%{http_code}' "$@" 2>/dev/null \
      <<<"${token:+header = \"Authorization: Bearer $token\"}"
  )
  rc=$?
  [ "$rc" != 28 ] || HANGS=$((HANGS + 1))
  [ "$rc" = 0 ] || STATUS=000
}

# token <account>: puts a token of it into TOKEN; empty when there is none. floci-gcp gives one to everybody who asks, if the account is
# there and switched on.
token() {
  http token "" -X POST "${JSON[@]}" --data '{"scope":["https://www.googleapis.com/auth/cloud-platform"]}' \
    "$DEVLAB_GCP_URL/v1/projects/-/serviceAccounts/$1@$PROJECT.iam.gserviceaccount.com:generateAccessToken"
  TOKEN=$(jq -r '.accessToken // empty | select(test("^[A-Za-z0-9._-]{20,300}$"))' "$DIR/token" 2>/dev/null)
  rm -f "$DIR/token"
}

# read_file <token> <bucket> <file>; the text is in $DIR/content. write_file: the same, a small new file.
read_file() { http content "$1" "$DEVLAB_GCP_URL/storage/v1/b/$2/o/$3?alt=media"; }
write_file() {
  http written "$1" -X POST -H 'content-type: text/plain' --data devlab-check \
    "$DEVLAB_GCP_URL/upload/storage/v1/b/$2/o?uploadType=media&name=$3"
}
# refused: the answer to a stranger. The real Google says 401 to somebody without a token, floci-gcp 403.
refused() { [ "$STATUS" = 403 ] || [ "$STATUS" = 401 ]; }

# back: takes away what this check or a killed one has made. In the learner's two buckets that is a test file, if somebody could write
# there. Deleted with its generation: in a bucket that keeps old versions a file would only be hidden otherwise.
back() {
  local bucket email file generation
  [ -n "$ADMIN" ] || return 0
  http buckets "$ADMIN" "$DEVLAB_GCP_URL/storage/v1/b?project=$PROJECT&maxResults=1000"
  while read -r bucket; do
    http files "$ADMIN" "$DEVLAB_GCP_URL/storage/v1/b/$bucket/o?prefix=devlab-check-&versions=true&maxResults=1000"
    while read -r generation file; do
      http gone "$ADMIN" -X DELETE "$DEVLAB_GCP_URL/storage/v1/b/$bucket/o/$file?generation=$generation"
    done < <(jq -r '.items[]? | select((.name | test("^devlab-check-[0-9a-f]+$")) and ("\(.generation)" | test("^[0-9]+$"))) | "\(.generation) \(.name)"' "$DIR/files" 2>/dev/null)
    if [[ $bucket == devlab-check-* ]]; then http gone "$ADMIN" -X DELETE "$DEVLAB_GCP_URL/storage/v1/b/$bucket"; fi
  done < <(jq -r --arg project "$PROJECT" '.items[]?.name
    | select(. == "\($project)-prices" or . == "\($project)-salaries" or test("^devlab-check-[0-9a-f]+$"))' "$DIR/buckets" 2>/dev/null)
  http accounts "$ADMIN" "$DEVLAB_GCP_URL/v1/projects/$PROJECT/serviceAccounts?pageSize=100"
  while read -r email; do
    http gone "$ADMIN" -X DELETE "$DEVLAB_GCP_URL/v1/projects/$PROJECT/serviceAccounts/$email"
  done < <(jq -r '.accounts[]?.email | select(test("^devlab-check-[0-9a-f]+@[a-z0-9.-]+$"))' "$DIR/accounts" 2>/dev/null)
}

# control: at this moment, an account of the check with the right role may read in the check's bucket, and not write; a stranger and
# somebody with a made-up token may do neither. Then OTHER is a token of this account, and $CHECKER its bucket with one file.
control() {
  CHECKER=devlab-check-$(devlab_cloud_random 5)
  MADE_UP=made-up-$(devlab_cloud_random 16)
  OTHER=""
  http made "$ADMIN" -X POST "${JSON[@]}" --data "{\"accountId\":\"$CHECKER\"}" "$DEVLAB_GCP_URL/v1/projects/$PROJECT/serviceAccounts"
  [ "$STATUS" = 200 ] || return 1
  http made "$ADMIN" -X POST "${JSON[@]}" --data "{\"name\":\"$CHECKER\"}" "$DEVLAB_GCP_URL/storage/v1/b?project=$PROJECT"
  [ "$STATUS" = 200 ] || return 1
  write_file "$ADMIN" "$CHECKER" "$CHECKER"
  [ "$STATUS" = 200 ] || return 1
  http made "$ADMIN" -X PUT "${JSON[@]}" --data "{\"bindings\":[
    {\"role\":\"roles/storage.admin\",\"members\":[\"serviceAccount:deployer@$PROJECT.iam.gserviceaccount.com\"]},
    {\"role\":\"roles/storage.objectViewer\",\"members\":[\"serviceAccount:$CHECKER@$PROJECT.iam.gserviceaccount.com\"]}]}" \
    "$DEVLAB_GCP_URL/storage/v1/b/$CHECKER/iam"
  [ "$STATUS" = 200 ] || return 1
  token "$CHECKER"
  OTHER=$TOKEN
  [ -n "$OTHER" ] || return 1
  read_file "$OTHER" "$CHECKER" "$CHECKER"
  [ "$STATUS" = 200 ] && [ "$(head -c 100 "$DIR/content" | tr -d '\0')" = devlab-check ] || return 1
  write_file "$OTHER" "$CHECKER" "$CHECKER"
  [ "$STATUS" = 403 ] || return 1
  read_file "" "$CHECKER" "$CHECKER"
  refused || return 1
  read_file "$MADE_UP" "$CHECKER" "$CHECKER"
  refused
}

# --- What the answers say ---

# missing: which of the five parts aren't in the state, as "good" or a list. Nothing when nobody can say. The right has to be one that
# lets somebody read: with another one the plan would be empty, too, and the real right could be made by hand.
missing() {
  jq -r --arg bucket "$BUCKET" --arg email "$EMAIL" '
    [.values.root_module // {} | recurse(.child_modules[]?) | .resources[]? | select(.mode == "managed")] as $all
    | def none(condition; $name): if any($all[]; condition) then empty else $name end;
      def in_bucket: ((.values.bucket // "") | ltrimstr("b/")) == $bucket;
      [ none(.type == "google_storage_bucket" and .values.name == $bucket; "the bucket \($bucket)"),
        none(.type == "google_storage_bucket_object" and in_bucket and .values.name == "prices.csv"; "the file prices.csv in it"),
        none(.type == "google_service_account" and .values.email == $email; "the service account price-reader"),
        none((.type | test("^google_storage_bucket_iam_(member|binding|policy)$")) and in_bucket and (.values | tostring
          | contains($email) and test("roles/storage\\.(objectViewer|objectUser|objectAdmin|admin)[^A-Za-z]")); "a rule on the bucket that lets price-reader read (with roles/storage.objectViewer, for example)"),
        none(.type == "google_cloud_run_v2_service" and .values.name == "shop"; "the Cloud Run service shop") ]
      | if length == 0 then "good" else join(", ") end' "$DIR/state" 2>/dev/null | devlab_cloud_plain
}

# roles <file> <member>: the roles that a policy gives to it, separated by ", ".
roles() {
  jq -r --arg member "$2" '[.bindings[]? | select(any(.members[]?; ascii_downcase == ($member | ascii_downcase))) | .role] | unique | join(", ")' \
    "$DIR/$1" 2>/dev/null | devlab_cloud_plain
}

# other <file> <roles, as a regex>: the first one with such a role who isn't deployer, price-reader or an owner of the project, as
# "<name> <role>". An account of this project has its short name.
other() {
  jq -r --arg project "$PROJECT" --arg roles "$2" '
    ["serviceAccount:deployer@\($project).iam.gserviceaccount.com", "serviceAccount:price-reader@\($project).iam.gserviceaccount.com",
      "projectOwner:\($project)" | ascii_downcase] as $known
    | first(.bindings[]? | .role as $role | select($role | test($roles)) | .members[]? | select(ascii_downcase | IN($known[]) | not)
      | "\(ltrimstr("serviceAccount:") | rtrimstr("@\($project).iam.gserviceaccount.com")) \($role)")' "$DIR/$1" 2>/dev/null | devlab_cloud_plain
}

# open_lists: a ready-made access list of the code that opens the bucket or a file in it, as "<resource> says <list>", or "nobody". Nothing
# when nobody can say. The emulator ignores such lists, so its own answer doesn't show them; on the real Google Cloud they count.
open_lists() {
  jq -r --arg bucket "$BUCKET" '[.values.root_module // {} | recurse(.child_modules[]?) | .resources[]?
      | select(.mode == "managed" and (.type | startswith("google_storage_")) and ((.values.bucket // "") | ltrimstr("b/")) == $bucket)
      | .address as $address | (.values.predefined_acl, .values.default_acl) | strings
      | select(ascii_downcase | IN("publicread", "publicreadwrite", "authenticatedread")) | "\($address) says \(.)"] | first // "nobody"' \
    "$DIR/state" 2>/dev/null | devlab_cloud_plain
}

# --- Is the cloud there? ---

# After a restart Docker may still be on its way.
if [ "$(systemctl is-active docker)" = activating ]; then devlab_cloud_until 60 systemctl is-active --quiet docker; fi
if ! systemctl is-active --quiet docker || ! devlab_cloud_until 60 devlab_gcp_services_ok; then
  check "the cloud answers" false
  if ! systemctl is-active --quiet docker; then
    info "Docker doesn't run in this VM, and the cloud runs in it: sudo systemctl start docker"
  elif [ -z "$(timeout 10 docker ps -q --filter 'name=^/floci-gcp$')" ]; then
    info "The emulator of Google Cloud doesn't run: docker ps -a, then docker start floci-gcp"
  else
    info "The emulator of Google Cloud doesn't answer as it should. If it stays like this, click Reset."
  fi
  finish
fi
PROJECT=$(head -c 100 "$NOTES/project" 2>/dev/null)
WORD=$(head -c 100 "$NOTES/word" 2>/dev/null)
if [[ ! $PROJECT =~ ^acme-[0-9a-f]{6}$ || ! $WORD =~ ^word-[0-9a-f]{8}$ || ! -s $NOTES/prices.csv ]]; then
  check "the lab is set up" false
  info "The setup of this lab didn't finish. Click Reset."
  finish
fi
BUCKET=$PROJECT-prices
EMAIL=price-reader@$PROJECT.iam.gserviceaccount.com
devlab_cloud_alone
cleanup() {
  devlab_cloud_code_back
  # Also when the emulator hung in the middle: perhaps it answers again.
  HANGS=0
  back
}
DIR=$(devlab_cloud_temp folder) || exit 1
trap 'cleanup; rm -rf "${DEVLAB_CLOUD_WORK:?}"' EXIT
trap 'exit 1' INT TERM HUP
token deployer
ADMIN=$TOKEN
# Without it every request below would come from a stranger, and what one of them makes would stay.
if [ -z "$ADMIN" ]; then
  devlab_cloud_line "the cloud answers" "$BROKEN"
  finish
fi
cleanup

# --- The code ---

# code <file> <seconds> <command...>: in the copy, as `learner`, with these limits and settings (devlab_cloud_code).
# shellcheck disable=SC2034 # devlab_cloud_code gets its name
LIMITS=(MemoryMax=1500M MemorySwapMax=0 IPAddressDeny=any IPAddressAllow=localhost "IPAddressAllow=$DEVLAB_CLOUD_SUBNET")
code() { devlab_cloud_code "$DIR/$1" "$2" LIMITS DEVLAB_GCP_SETTINGS "${@:3}"; }

WHY="" STATE=""
if ! devlab_cloud_code_copy shop-google "$DIR/copy" LIMITS DEVLAB_GCP_SETTINGS; then
  WHY="The check can't copy the folder ~/shop-google. Is it there, smaller than 20 MB, and no file in it bigger than 5 MB?"
elif [ ! -f "$DEVLAB_CLOUD_CODE/copy/terraform.tfstate" ]; then
  WHY="There is no terraform.tfstate in ~/shop-google, so nothing was built from there yet, or the state has another place (a backend in the code). In this folder: tofu init, tofu plan, tofu apply."
elif ! code init 20 bash -c 'tofu init -no-color -input=false >/dev/null && cat .terraform/terraform.tfstate'; then
  WHY="tofu init doesn't work in the copy. $(devlab_cloud_code_errors "$DIR/init")"
elif ! devlab_cloud_code_ours "$DIR/init"; then
  WHY="The code gives the state another place. In this lab it is the file terraform.tfstate in ~/shop-google, so take the backend out of the code."
else
  code plan 45 tofu plan -no-color -input=false -detailed-exitcode
  case $? in
    0) ;;
    2)
      WHY=$(devlab_cloud_code_changes "$DIR/plan")
      WHY="tofu plan still wants to do something: ${WHY:-other outputs}. Either tofu apply is missing, or somebody has changed the cloud by hand."
      if grep -qE '^ *~ source +=' "$DIR/plan"; then
        WHY+=" Or is the file named with its whole path? In the check's copy that is another one. Write source = \"prices.csv\", without abspath or path.cwd."
      fi
      ;;
    *) WHY="tofu plan doesn't work in the copy. $(devlab_cloud_code_errors "$DIR/plan")" ;;
  esac
  if code state 15 tofu show -json && jq -e .format_version "$DIR/state" >/dev/null 2>&1; then STATE=yes; fi
fi
devlab_cloud_line "$M_PLAN" "$WHY"
if [ -z "$STATE" ]; then
  devlab_cloud_later "whether all parts are in the state. First OpenTofu has to work with ~/shop-google."
else
  ANSWER=$(missing)
  case "$ANSWER" in
    good) WHY="" ;;
    "") WHY=$BROKEN ;;
    *) WHY="Not in the state: $ANSWER. It isn't there yet, it has another name than in the task, or it was made by hand. Whoever builds all this again from the code won't have it." ;;
  esac
  devlab_cloud_line "$M_STATE" "$WHY"
fi

# --- Who may read? ---

# What is written: the rules of the project, the bucket and its rules, the account.
http project-rules "$ADMIN" -X POST "${JSON[@]}" --data '{"options":{"requestedPolicyVersion":3}}' "$DEVLAB_GCP_URL/v1/projects/$PROJECT:getIamPolicy"
PROJECT_RULES=""
if [ "$STATUS" = 200 ] && jq -e '.bindings | type == "array"' "$DIR/project-rules" >/dev/null 2>&1; then PROJECT_RULES=yes; fi
if [ "$STATUS" = 403 ]; then
  # From here on this is the reason for everything that deployer can't do any more.
  BROKEN="The rules of the project were replaced, and now even deployer may do nothing. google_project_iam_policy does that: it throws away every rule that isn't in it. Only Reset helps, and it empties ~/shop-google: save your main.tf first, and take this block out of it."
fi
http bucket "$ADMIN" "$DEVLAB_GCP_URL/storage/v1/b/$BUCKET"
BUCKET_STATUS=$STATUS
http bucket-rules "$ADMIN" "$DEVLAB_GCP_URL/storage/v1/b/$BUCKET/iam?optionsRequestedPolicyVersion=3"
BUCKET_RULES=""
if [ "$STATUS" = 200 ] && jq -e 'type == "object"' "$DIR/bucket-rules" >/dev/null 2>&1; then BUCKET_RULES=yes; fi
http account "$ADMIN" "$DEVLAB_GCP_URL/v1/projects/$PROJECT/serviceAccounts/$EMAIL"
ACCOUNT=$STATUS
OWN=$(roles bucket-rules "serviceAccount:$EMAIL")
WIDE=$(roles project-rules "serviceAccount:$EMAIL")

READS=""
if ! control; then
  for MESSAGE in "$M_READ" "$M_WRITE" "$M_OTHER" "$M_STRANGER"; do devlab_cloud_line "$MESSAGE" "$BROKEN"; done
elif [ "$BUCKET_STATUS" = 404 ]; then
  devlab_cloud_line "$M_READ" "There is no bucket $BUCKET yet."
  devlab_cloud_later "who may do what with it."
else
  # price-reader
  if [ "$BUCKET_STATUS" != 200 ] || [ -z "$BUCKET_RULES" ]; then
    WHY=$BROKEN
  elif [ "$ACCOUNT" = 404 ]; then
    WHY="There is no service account price-reader in the project $PROJECT yet."
  elif [ "$ACCOUNT" != 200 ]; then
    WHY=$BROKEN
  elif jq -e '.disabled == true' "$DIR/account" >/dev/null 2>&1; then
    WHY="The service account price-reader is switched off (disabled)."
  else
    token price-reader
    READER=$TOKEN
    # Without a token the check would only be one more stranger.
    if [ -n "$READER" ]; then read_file "$READER" "$BUCKET" prices.csv; else STATUS=000; fi
    case "$STATUS" in
      200)
        if cmp -s "$DIR/content" "$NOTES/prices.csv"; then WHY="" READS=yes; else WHY="price-reader can read prices.csv, but it isn't the file that the lab has put into ~/shop-google."; fi
        ;;
      404) WHY="There is no file prices.csv in the bucket $BUCKET." ;;
      403)
        if [ -z "$OWN" ]; then
          WHY="price-reader is refused (403): no rule of the bucket names it. The bucket needs one that gives it a role."
        else
          WHY="price-reader is refused (403). Its role on the bucket: $OWN. That doesn't let it read here. Either the role isn't for reading, or the emulator doesn't know it (it knows only some of Google's), or the rule has a condition. roles/storage.objectViewer works without a condition."
        fi
        ;;
      *) WHY=$BROKEN ;;
    esac
  fi
  devlab_cloud_line "$M_READ" "$WHY"

  # Whoever may do nothing at all is refused everywhere. That proves nothing.
  if [ -z "$READS" ]; then
    devlab_cloud_later "whether price-reader can do more than that. First it has to read the price list."
  else
    write_file "$READER" "$BUCKET" "devlab-check-$(devlab_cloud_random 5)"
    # Roles that the emulator doesn't know change nothing here, and on the real Google Cloud they do.
    MORE=$(tr ',' '\n' <<<"$OWN" | tr -d ' ' | grep -vxE 'roles/storage\.(objectViewer|legacyObjectReader|legacyBucketReader|bucketViewer)' | paste -sd ' ' -)
    case "$STATUS" in
      200) WHY="It can write: a test file of the check went in. (The check has taken it away.) Its role on the bucket: ${OWN:-none}; in the whole project: ${WIDE:-none}." ;;
      403)
        if [[ $MORE =~ (projects|organizations)/ ]]; then
          WHY="On the bucket it has a role that isn't one of Google's own: $MORE. The check doesn't look into such a role. Take one of Google's that only reads."
        elif [ -n "$MORE" ]; then
          WHY="On the bucket it has a role that is for more than reading files: $MORE."
        else
          WHY=""
        fi
        ;;
      *) WHY=$BROKEN ;;
    esac
    devlab_cloud_line "$M_WRITE" "$WHY"

    WHY=""
    for NAME in "$PROJECT-salaries salaries.csv" "$CHECKER $CHECKER"; do
      read_file "$ADMIN" "${NAME% *}" "${NAME#* }"
      if [ "$STATUS" = 404 ] && [[ $NAME == *salaries.csv ]]; then
        WHY="The bucket $PROJECT-salaries or its file is gone. It belongs to somebody else, and the check needs it. Click Reset."
        break
      fi
      [ "$STATUS" = 200 ] || { WHY=$BROKEN; break; }
      read_file "$READER" "${NAME% *}" "${NAME#* }"
      case "$STATUS" in
        403) ;;
        200)
          WHY="It can read in the bucket ${NAME% *}."
          if [ -n "$WIDE" ]; then WHY+=" In the whole project it has the role $WIDE, and that counts for every bucket, also for those of tomorrow. The rule belongs on the one bucket."; fi
          break
          ;;
        *) WHY=$BROKEN; break ;;
      esac
    done
    if [ -z "$WHY" ]; then
      # A role that the emulator doesn't know has no effect here, but on the real Google Cloud.
      http salaries-rules "$ADMIN" "$DEVLAB_GCP_URL/storage/v1/b/$PROJECT-salaries/iam?optionsRequestedPolicyVersion=3"
      if [ "$STATUS" != 200 ] || ! jq -e 'type == "object"' "$DIR/salaries-rules" >/dev/null 2>&1; then
        WHY=$BROKEN
      else
        MORE=$(roles salaries-rules "serviceAccount:$EMAIL")
        [ -z "$MORE" ] || WHY="On the bucket $PROJECT-salaries it has the role $MORE. It needs no role there."
      fi
    fi
    devlab_cloud_line "$M_OTHER" "$WHY"
  fi

  # Everybody else. First what is written, for two reasons: the check can ask as a stranger and as its own account, but not as every other
  # one; and a role that this emulator doesn't know has no effect here, but on the real Google Cloud.
  PUBLIC=""
  for NAME in allUsers allAuthenticatedUsers; do
    MORE=$(roles bucket-rules "$NAME")
    [ -z "$MORE" ] || PUBLIC="$NAME has the role $MORE"
  done
  ONE=$(other bucket-rules .)
  WHERE="on the bucket"
  if [ -z "$ONE" ]; then
    ONE=$(other project-rules '^roles/(owner|editor|storage\..*)$')
    WHERE="in the project, so in every bucket"
  fi
  WHY=""
  if [ "$BUCKET_STATUS" != 200 ] || [ -z "$BUCKET_RULES" ] || [ -z "$PROJECT_RULES" ]; then
    WHY=$BROKEN
  elif [ -n "$PUBLIC" ]; then
    WHY="A rule of the bucket is for everybody: $PUBLIC. allUsers is the whole world, and allAuthenticatedUsers is everybody with any Google account."
  elif [ -n "$ONE" ]; then
    WHY="${ONE% *} has the role ${ONE##* } $WHERE. Only price-reader may read the list."
    if [ "${ONE% *}" = tea-guest ]; then WHY+=" It is the account of the tutorial's tea shop. This takes the tea shop away: cd ~/practice/tea && tofu destroy"; fi
  else
    read_file "$ADMIN" "$BUCKET" prices.csv
    if [ "$STATUS" = 404 ]; then
      WHY="There is no file prices.csv in the bucket $BUCKET, so nobody could try to read it."
    elif [ "$STATUS" != 200 ]; then
      WHY=$BROKEN
    else
      # The file's own list (ACL) has no effect here, and opens the file on the real Google Cloud. Google itself writes the project's owners,
      # editors and viewers into it. 400: the bucket has no such lists.
      http acl "$ADMIN" "$DEVLAB_GCP_URL/storage/v1/b/$BUCKET/o/prices.csv/acl"
      if [ "$STATUS" = 200 ]; then
        MORE=$(jq -r --arg at "$PROJECT.iam.gserviceaccount.com" 'if (.items | type) == "array" then
            [.items[].entity | strings | select(IN("allUsers", "allAuthenticatedUsers") or test("^(user|group|domain)-"))
              | select(IN("user-deployer@\($at)", "user-price-reader@\($at)") | not)] | first // "nobody" else empty end' \
          "$DIR/acl" 2>/dev/null | devlab_cloud_plain)
        case "$MORE" in
          nobody) ;;
          "") WHY=$BROKEN ;;
          *) WHY="The file prices.csv has an access list of its own (ACL), and it is open for $MORE. Take it away, and write uniform_bucket_level_access = true into the bucket: then such lists don't count." ;;
        esac
        if [ -z "$WHY" ] && [ -n "$STATE" ]; then
          MORE=$(open_lists)
          case "$MORE" in
            nobody) ;;
            "") WHY=$BROKEN ;;
            *) WHY="Your code has a ready-made access list (ACL) for others than price-reader: $MORE. This emulator ignores it; on the real Google Cloud the file could be open. Take it away, and write uniform_bucket_level_access = true into the bucket: then such lists don't count." ;;
          esac
        fi
      elif [ "$STATUS" != 400 ]; then
        WHY=$BROKEN
      fi
    fi
    if [ -z "$WHY" ]; then
      for NAME in "a stranger without a token" "a stranger with a made-up token" "another account of the project"; do
        case "$NAME" in *without*) TOKEN="" ;; *made-up*) TOKEN=$MADE_UP ;; *) TOKEN=$OTHER ;; esac
        read_file "$TOKEN" "$BUCKET" prices.csv
        if [ "$STATUS" = 200 ]; then WHY="${NAME^} can read it."; break; fi
        refused || { WHY=$BROKEN; break; }
      done
    fi
  fi
  devlab_cloud_line "$M_STRANGER" "$WHY"
fi

# --- The project ---

if [ -z "$PROJECT_RULES" ]; then
  WHY=$BROKEN
elif [[ ", $WIDE, " =~ ", roles/"(editor|owner)", " ]]; then
  WHY="It has the role $WIDE in the project. That is for almost everything in it, and far too much for an account that reads one file."
elif [ -n "$WIDE" ]; then
  WHY="It has the role $WIDE in the project, so in every part of it. The task needs only a rule on the bucket."
elif [ "$ACCOUNT" = 404 ]; then
  WHY="There is no service account price-reader yet."
elif [ "$ACCOUNT" != 200 ]; then
  WHY=$BROKEN
else
  WHY=""
fi
devlab_cloud_line "$M_PROJECT" "$WHY"

# --- Cloud Run ---

# up: Docker answers, and every container of the service runs. After a restart of the VM they come back a moment later (devlab_gcp_back), and
# a visit that is too early makes the emulator forget them for good. So nobody visits before that.
up() {
  local states
  states=$(timeout 5 docker ps -a --filter 'name=^/?floci-gcp-cloudrun-shop-shop-[0-9]' --format '{{.State}}') || return 1
  # Without any container there is nothing to wait for: the visit says 503 then.
  ! grep -vx running <<<"$states" | grep -q .
}

# visit: one request to the service, 2 seconds. Its name comes from the cloud, so nobody is asked where it is: with --resolve it is this VM.
visit() {
  local text
  rm -f "$DIR/page"
  STATUS=$(
    exec 9>&-
    ulimit -f 100
    curl -q -g -s -m 2 --proto '=http' --noproxy '*' --resolve "$HOST:4588:127.0.0.1" -o "$DIR/page" -w '%{http_code}' "http://$HOST:4588/" 2>/dev/null
  )
  text=$(head -c 200 "$DIR/page" 2>/dev/null | tr -d '\0')
  FOUND=-
  if [[ $text =~ ^Hello\ from\ go-hello\ ([A-Za-z0-9._-]+)\ on\ [A-Za-z0-9._-]+$ ]]; then FOUND=${BASH_REMATCH[1]}; fi
  if [[ $text =~ ^Hello\ from\ go-hello\ on\ [A-Za-z0-9._-]+$ ]]; then FOUND=none; fi
}

http service "$ADMIN" "$DEVLAB_GCP_URL/v2/projects/$PROJECT/locations/europe-west1/services/shop"
SERVICE=$STATUS
HOST=$(jq -r '.uri // empty' "$DIR/service" 2>/dev/null | head -n 1)
HOST=${HOST#http://} HOST=${HOST%:4588}
# The newest version has to be the one that answers. When it doesn't start, the emulator (like Google) keeps the old one, and tofu's plan can
# be empty all the same: the code and the service agree, only nothing runs like that.
NEWEST=$(jq -r 'if .reconciling == true then "starting"
  elif (.latestCreatedRevision // "") != "" and .latestCreatedRevision == .latestReadyRevision and .terminalCondition.state == "CONDITION_SUCCEEDED" then "ready"
  elif (.latestReadyRevision // "") != "" then "old" else "nothing" end' "$DIR/service" 2>/dev/null)
if [ "$SERVICE" = 404 ]; then
  devlab_cloud_line "$M_RUN" "There is no Cloud Run service shop in the region europe-west1 yet."
  devlab_cloud_later "as whom it runs."
elif [ "$SERVICE" != 200 ] || [ -z "$NEWEST" ] || [[ ! $HOST =~ ^shop-[0-9a-f]{12}\.europe-west1\.run\.localhost\.floci\.io$ ]]; then
  devlab_cloud_line "$M_RUN" "$BROKEN"
  devlab_cloud_later "as whom it runs."
elif [ "$NEWEST" != ready ]; then
  case "$NEWEST" in
    starting) WHY="Cloud Run is just starting a new version of shop. Check again when tofu apply has finished." ;;
    old) WHY="The newest version of shop didn't start, so the visitors still get the old one." ;;
    *) WHY="The service shop is there, but its first version didn't start, so nobody answers." ;;
  esac
  if [ "$NEWEST" != starting ]; then WHY+=" Is the image localhost/devlab/hello:1, letter for letter? The error of tofu apply says more."; fi
  devlab_cloud_line "$M_RUN" "$WHY"
  devlab_cloud_later "as whom it runs."
elif ! devlab_cloud_until 30 up; then
  devlab_cloud_line "$M_RUN" "$BROKEN"
  devlab_cloud_later "as whom it runs."
else
  UNTIL=$(($(devlab_cloud_uptime) + 20))
  while :; do
    visit
    if [ "$STATUS" = 200 ] || [ "$(devlab_cloud_uptime)" -ge "$UNTIL" ]; then break; fi
    sleep 1
  done
  case "$STATUS $FOUND" in
    "200 $WORD") WHY="" ;;
    "200 none") WHY="The app answers, but it doesn't know its version. It reads it from the environment variable APP_VERSION (a block env in the container)." ;;
    "200 -") WHY="Something answers, but it isn't the app with one word as its version. The image is localhost/devlab/hello:1. Is there a newline in APP_VERSION? trimspace(...) takes it away." ;;
    200\ *) WHY="The app says $FOUND, and not the word that the lab has put into ~/shop-google/VERSION." ;;
    503\ *) WHY="The emulator has no running container for the service. That can happen after a restart of this VM. This makes a new one (use your name of the resource): tofu apply -replace=google_cloud_run_v2_service.shop" ;;
    000\ *) WHY="No answer from the service within 2 seconds." ;;
    *) WHY="The service answers with the status $STATUS, and not with the page." ;;
  esac
  devlab_cloud_line "$M_RUN" "$WHY"

  RUNS_AS=$(jq -r '.template.serviceAccount // ""' "$DIR/service" 2>/dev/null | devlab_cloud_plain 200)
  case "$RUNS_AS" in
    "$EMAIL") WHY="" ;;
    "") WHY="The service names no account (service_account in the template). On the real Google Cloud it then gets the project's default one, and in many projects that is an editor." ;;
    *) WHY="It runs as $RUNS_AS." ;;
  esac
  devlab_cloud_line "$M_AS" "$WHY"
fi

devlab_cloud_end
