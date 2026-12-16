#!/usr/bin/env bash
# Lab 5.7 (ci, boss): acme/hello is live in an old version, and its pipeline has four faults:
#   1. it listens to pushes to a branch that doesn't exist any more (master);
#   2. a failing test doesn't stop it (go test ... || true), and main has such a bug;
#   3. the registry token in the secret was deleted;
#   4. the last job deploys an image name that nobody pushes (latest).
# Safe to run more than once.
set -euo pipefail
# shellcheck source=/dev/null
source /opt/devlab/lib/hello-repo.sh

devlab_ci_reset
dir=$(mktemp -d)
trap 'rm -rf "$dir"' EXIT
repo=$dir/hello
token=$(devlab_hello_registry_token pipeline)

# A healthy past: the first version, built and pushed as the pipeline once did.
devlab_hello_files "$repo"
devlab_hello_workflow "$repo" broken
devlab_hello_publish "$repo" REGISTRY_TOKEN "$token"
sha=$(git -C "$repo" rev-parse HEAD)
image=ci:3000/acme/hello:$sha
(cd "$repo" && HOME=/root GOTOOLCHAIN=local CGO_ENABLED=0 go build -o hello . &&
  docker build -q --build-arg "VERSION=$sha" -t "$image" . >/dev/null)
export DOCKER_CONFIG=$dir/docker
docker login ci:3000 -u learner --password-stdin <<<"$token" >/dev/null 2>&1
docker push -q "$image" >/dev/null
docker image rm "$image" >/dev/null
devlab_hello_environments "$image" production

# Friday: the token is deleted. Then two commits that never got live, one of them with a bug.
curl -fsS -X DELETE -u "learner:$DEVLAB_GITEA_LEARNER_PASSWORD" \
  "$DEVLAB_GITEA_URL/api/v1/users/learner/tokens/pipeline"
cd "$repo"
sed -i 's/"Hello from hello %s on %s\\n"/"Welcome to Acme Tea! This is hello %s on %s.\\n"/' main.go
devlab_hello_commit "$repo" "A friendlier greeting" Nodira
sed -i 's/{"status":"UP"}/{"status":"GREAT"}/' main.go
devlab_hello_commit "$repo" "Happier health" Nodira
git diff --quiet HEAD~2 -- main.go && { echo "The commits were not made."; exit 1; }
devlab_gitea_git "$repo" push -q "$DEVLAB_GITEA_URL/$DEVLAB_HELLO" main
sudo -iu learner git -C hello pull -q

# The tutorial's practice files.
lab=/opt/devlab/run/5.7-push-to-production/files
install -d -o learner -g learner -m 755 /home/learner/practice
install -o learner -g learner -m 644 "$lab/ci.yml" /home/learner/practice/
install -o learner -g learner -m 755 "$lab/test.sh" /home/learner/practice/

echo "Lab ready: production runs an old version of hello, and no push gets there any more."
