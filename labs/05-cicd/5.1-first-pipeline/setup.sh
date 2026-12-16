#!/usr/bin/env bash
# Lab 5.1 (ci): a clean Gitea with acme/hello without a pipeline, and Nodira's pull request: a new
# greeting, and a changed health answer that the tests notice. Safe to run more than once.
set -euo pipefail
# shellcheck source=/dev/null
source /opt/devlab/lib/hello-repo.sh

devlab_ci_reset
dir=$(mktemp -d)
trap 'rm -rf "$dir"' EXIT
devlab_hello_files "$dir/hello"
devlab_hello_publish "$dir/hello"

# Nodira's password is nobody's business: the account only signs the pull request.
devlab_gitea_api POST /admin/users "{\"username\":\"nodira\",\"email\":\"nodira@ci.invalid\",
  \"password\":\"$(openssl rand -hex 20)\",\"must_change_password\":false}" >/dev/null
devlab_gitea_api PUT /repos/acme/hello/collaborators/nodira '{"permission":"write"}'
cd "$dir/hello"
git switch -q -c friendly-greeting
sed -i 's/"Hello from hello %s on %s\\n"/"Welcome to Acme Tea! This is hello %s on %s.\\n"/' main.go
sed -i 's/{"status":"UP"}/{"status":"GREAT"}/' main.go
git diff --quiet && { echo "The bug was not added."; exit 1; }
devlab_hello_commit "$dir/hello" "A friendlier greeting" Nodira
devlab_gitea_git "$dir/hello" push -q "$DEVLAB_GITEA_URL/$DEVLAB_HELLO" friendly-greeting
devlab_gitea_api POST "/repos/$DEVLAB_HELLO/pulls?sudo=nodira" '{"title":"A friendlier greeting",
  "body":"Our guests deserve more than \"Hello\". I only changed two texts, nothing can break.",
  "head":"friendly-greeting","base":"main"}' >/dev/null
# The clone is older than this branch; git switch only finds what it has fetched.
sudo -iu learner git -C hello fetch -q

# The tutorial's practice files.
lab=/opt/devlab/run/5.1-first-pipeline/files
install -d -o learner -g learner -m 755 /home/learner/practice
install -o learner -g learner -m 755 "$lab/greet.sh" "$lab/test.sh" /home/learner/practice/
install -o learner -g learner -m 644 "$lab/ci.yml" /home/learner/practice/

echo "Lab ready: acme/hello on Gitea without a pipeline, pull request 1 is open, your clone is in ~/hello."
