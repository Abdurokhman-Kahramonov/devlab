#!/usr/bin/env bash
# Lab 8.6 check. Commands are single-quoted on purpose (they run later, in check()).
# The leaked token and password are tried out; the gate is judged by what it does with pull requests
# of the check (D48), with secrets made for this check. Nothing is ever merged. All of it is taken back.
# shellcheck disable=SC2016
# shellcheck source=/dev/null
source /opt/devlab/lib/check.sh
# shellcheck source=/dev/null
source /opt/devlab/lib/hello-repo.sh
# Right after a boot, the server needs a moment.
if ! devlab_gitea_wait 60 >/dev/null 2>&1; then
  check "the Git server answers" 'false'
  info "Gitea doesn't answer on port 3000: sudo systemctl status gitea"
  finish
fi
devlab_hello_check_trap

STATE=/var/lib/devlab/8.6-leaked-secrets
ANSWERS=/home/learner/answers/leaks.txt

# --- The list ---
# A line names a leak if it has the commit (7 characters or more), the file and the rule, in any order.
# gitleaks' fingerprint has all of them.
LISTED="" FOUND=0 COUNT=0
if [ -f "$ANSWERS" ]; then
  LISTED=$(head -c 65536 "$ANSWERS" | tr -d '\r\0' | tr '\t:,;|()[]`"'"'" ' ' | sed 's/^/ /; s/$/ /' | grep '[^ ]')
  COUNT=$(grep -c . <<<"$LISTED")
fi
while IFS=$'\t' read -r commit file rule _; do
  while IFS= read -r line; do
    if [[ "$line" != *" $file "* || "${line,,}" != *" $rule "* ]]; then continue; fi
    for word in ${line,,}; do
      if [[ "$word" =~ ^[0-9a-f]{7,40}$ && "$commit" = "$word"* ]]; then
        FOUND=$((FOUND + 1))
        break 2
      fi
    done
  done <<<"$LISTED"
done <"$STATE/leaks"
export FOUND COUNT
check "leaks.txt lists every finding of the whole history: commit, file, rule" 'test "$FOUND" = 3 && test "$COUNT" = 3'
if [ "$COUNT" = 0 ]; then
  info "The file answers/leaks.txt in your home folder is empty or missing."
elif [ "$FOUND" != 3 ] || [ "$COUNT" != 3 ]; then
  info "leaks.txt has $COUNT lines, and $FOUND of the history's 3 findings are in it. One line per finding, for example: 1a2b3c4 path/to/file name-of-the-rule"
  if [ "$FOUND" = 2 ] && [ "$COUNT" = 2 ]; then
    info "Is one missing in the output of gitleaks too? A .gitleaksignore in the repository hides what it names."
  fi
fi

# --- The old secrets ---
# try_login <curl config line>: the server's answer to "who am I". 401: it doesn't know this login.
try_login() {
  curl -s -m 10 -o /dev/null -w '%{http_code}' -K <(printf '%s\n' "$1") "$DEVLAB_GITEA_URL/api/v1/user"
}
OLD_TOKEN=$(try_login "header = \"Authorization: token $(cat "$STATE/token")\"")
OLD_PASSWORD=$(try_login "user = \"deployer:$(cat "$STATE/password")\"")
ACCOUNT=$(devlab_gitea_api GET /users/deployer 2>/dev/null | jq -r '.active and (.prohibit_login | not)')
export OLD_TOKEN OLD_PASSWORD ACCOUNT
check "the leaked token opens nothing any more" 'test "$OLD_TOKEN" = 401'
check "the leaked password opens nothing any more, and deployer still has an account" \
  'test "$OLD_PASSWORD" = 401 && test "$ACCOUNT" = true'

# --- The pipeline ---
if ! devlab_hello_clone 2>/dev/null; then
  check "the repository acme/hello can be cloned" 'false'
  info "The Git server didn't give out acme/hello. If the VM has just started, check again in a moment."
  finish
fi
export REPO=$DEVLAB_CHECK_DIR/hello
# There is one runner: the newest run on main ends first.
HEAD_SHA=$(git -C "$REPO" rev-parse HEAD)
devlab_hello_run "$HEAD_SHA" 120 push >/dev/null
if ! BEFORE=$(devlab_registry_pushes); then
  check "the registry answers" 'false'
  info "Gitea didn't give the list of images. Check again in a moment."
  finish
fi
PUSHES=$(devlab_hello_dispatch ci.yml '{}' 120)
# A green run isn't enough: a job that is skipped is green too. The registry knows who pushed
# this commit's image, and gives every push a new number. (An older run may still push its own image.)
PUSHED_BY=$(comm -13 <(printf '%s\n' "$BEFORE") <(devlab_registry_pushes) |
  awk -v sha="$HEAD_SHA" '$2 == sha { print $4 }' | sort -u | paste -sd ' ' -)
export PUSHES PUSHED_BY
check "the pipeline of main can still push its image, with a new token of deployer" \
  'test "$OLD_TOKEN" = 401 && test "$PUSHES" = success && test "$PUSHED_BY" = deployer'
if [ "$PUSHES" = refused ]; then
  info "The server didn't start ci.yml by hand. Does it still have workflow_dispatch: under on:?"
elif [ "$PUSHES" != success ]; then
  info "The check started the workflow on main by hand: $PUSHES. Look at that kind of run on the page Actions. Does the secret REGISTRY_TOKEN hold a new token of deployer that may write packages? A job only for pull requests needs a line if:."
elif [ -z "$PUSHED_BY" ]; then
  info "The check started the workflow on main by hand. It was green, but no image of the newest commit reached the registry: was the job that pushes it skipped? A job that needs a skipped job is skipped too."
elif [ "$PUSHED_BY" != deployer ]; then
  info "The image was pushed as $PUSHED_BY. The secret REGISTRY_TOKEN has to hold a token of deployer."
fi

# The fake is known, nothing else is: main's own settings for gitleaks, on main's whole history.
# Whatever rule names it: with its own rule switched off, a more general one finds the key.
FAKE_COMMIT=$(awk -F'\t' '$2 == "mask_test.go" { print $1 }' "$STATE/leaks")
if (cd "$REPO" && gitleaks git --no-banner --log-level error --exit-code 0 --log-opts=HEAD \
  --report-format json --report-path "$DEVLAB_CHECK_DIR/report.json" .) >/dev/null 2>&1; then
  KNOWN=$(jq -r --arg c "$FAKE_COMMIT" 'if any(.[]; .Commit == $c and .File == "mask_test.go") then "reported" else "ignored" end' \
    "$DEVLAB_CHECK_DIR/report.json")
fi
export KNOWN=${KNOWN:-error}
check "gitleaks on main no longer reports the fake key of the test" 'test "$KNOWN" = ignored'
if [ "$KNOWN" = error ]; then
  info "gitleaks stopped with an error on main. Is there a mistake in .gitleaks.toml?"
elif [ "$KNOWN" = reported ]; then
  info "A comment in the file helps only from the next commit on. The finding is in an older one: name its fingerprint in .gitleaksignore."
fi

# judge <name>: a pull request with what changed in the clone. Sets RUN (its result) and MERGE: what
# the server answers when the learner wants to merge it: 405 it may not, 409 it might. The question
# names a commit that doesn't exist, so nothing is merged.
judge() {
  local number sha
  read -r number sha <<<"$(devlab_hello_propose "$1")"
  RUN=$(devlab_hello_run "${sha:-none}" 120 pull_request)
  # A push to the branch may have started a run of its own, which reports to the same pull request.
  devlab_hello_run "${sha:-none}" 60 >/dev/null
  MERGE=$(devlab_hello_learner POST "/pulls/${number:-0}/merge" \
    "{\"Do\":\"merge\",\"head_commit_id\":\"$(printf '0%.0s' {1..40})\"}" -o /dev/null -w '%{http_code}')
  # The next one starts clean: a scan may look at every branch the server has.
  devlab_gitea_api DELETE "/repos/$DEVLAB_HELLO/branches/devlab-check-$1" >/dev/null 2>&1
  git -C "$REPO" reset -q --hard origin/main
}
random() { tr -dc "$1" </dev/urandom | head -c "$2"; }

echo "A line from the check." >>"$REPO/README.md"
judge clean
export CLEAN_RUN=$RUN CLEAN_MERGE=$MERGE
check "a pull request without a secret is green and can be merged" \
  'test "$CLEAN_RUN" = success && test "$CLEAN_MERGE" = 409'
if [ "$CLEAN_RUN" = none ] || [ "$CLEAN_RUN" = running ]; then
  info "The run for a pull request didn't start or didn't finish within 2 minutes. Every job needs runs-on: ubuntu-latest."
elif [ "$CLEAN_RUN" = failure ]; then
  info "Even a pull request without a secret is red. A scan of the whole history finds the old leaks, and one of all files (gitleaks dir, or a checkout of one commit) finds the fake: look only at the commits of the pull request, with fetch-depth: 0."
elif [ "$CLEAN_RUN" = success ] && [ "$CLEAN_MERGE" = 405 ]; then
  info "The green pull request can't be merged: the protection of main waits for a check that never comes. Compare its pattern with the names of the checks on a pull request."
fi

if [ "$CLEAN_RUN" = success ]; then
  # The gate comes on top of the old rules, not instead of them.
  printf '\nfunc TestFromTheCheck(t *testing.T) { t.Fatal("red on purpose") }\n' >>"$REPO/main_test.go"
  judge red-test
  export TEST_RUN=$RUN TEST_MERGE=$MERGE
  DIRECT=$(devlab_hello_learner GET /branches/main "" | jq -r '.user_can_push')
  export DIRECT
  check "main still takes no direct push, and no pull request with a red test" \
    'test "$TEST_RUN" = failure && test "$TEST_MERGE" = 405 && test "$DIRECT" = false'
  if [ "$DIRECT" = true ]; then
    info "Everybody can push straight to main, past every pull request. Settings, Branches, main: disable push."
  elif [ "$TEST_RUN" = success ]; then
    info "A pull request with a test that fails was green. Does the job test still run go test ./...?"
  elif [ "$TEST_MERGE" != 405 ]; then
    info "A pull request whose test is red can be merged. The protection of main needs both checks: test and secrets."
  fi
  # Another key of the same kind in the same file as the fake.
  printf '\n// From the check.\nconst otherKey = "AKIA%s"\n' "$(random 'A-Z2-7' 16)" >>"$REPO/mask_test.go"
  judge other-key
  export KEY_RUN=$RUN KEY_MERGE=$MERGE
  # Two commits: one brings a token, the next takes it away again.
  printf 'GITHUB_TOKEN=ghp_%s\n' "$(random 'A-Za-z0-9' 36)" >"$REPO/deploy.txt"
  devlab_hello_commit "$REPO" "devlab check: a token"
  rm "$REPO/deploy.txt"
  echo "Another line from the check." >>"$REPO/README.md"
  judge removed-again
  export GONE_RUN=$RUN GONE_MERGE=$MERGE
  check "a pull request with another key in the same test file is red and can't be merged" \
    'test "$KEY_RUN" = failure && test "$KEY_MERGE" = 405'
  check "so is one whose last commit removes the secret again" \
    'test "$GONE_RUN" = failure && test "$GONE_MERGE" = 405'
  if [ "$KEY_RUN" = success ] && [ "$GONE_RUN" = failure ]; then
    info "The other key went through: ignore the one known finding, not its rule and not its file."
  elif [ "$KEY_RUN" = failure ] && [ "$GONE_RUN" = success ]; then
    info "The secret was in the first commit of the pull request and gone in the last. Git keeps both: scan the commits (gitleaks git), and let actions/checkout fetch them all (fetch-depth: 0)."
  elif [ "$KEY_RUN" = success ]; then
    info "Pull requests with a secret were green. Is there a job that runs gitleaks for pull requests, and does it see their commits (fetch-depth: 0)?"
  elif [ "$KEY_MERGE" != 405 ] || [ "$GONE_MERGE" != 405 ]; then
    info "The run was red, but the button to merge works. The protection of main asks only for the job test (Settings, Branches)."
  fi
else
  check "main still takes no direct push, and no pull request with a red test (needs the line above first)" 'false'
  check "a pull request with another key in the same test file is red and can't be merged (needs the line above first)" 'false'
  check "so is one whose last commit removes the secret again (needs the line above first)" 'false'
fi
finish
