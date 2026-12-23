#!/usr/bin/env bash
# Lab 8.7 (ci): acme/hello is live in the namespace production, and its registry is private. The cluster
# reads it with the Secret `registry`, made by hand; the login in it is a token of the account `puller`,
# which may only read packages. The teammate's age key is made here too: the public half is in the
# repository, the private half only in $STATE, for the check. Token and key are new at every setup and
# in no file of devlab. Safe to run more than once.
set -euo pipefail
# shellcheck source=/dev/null
source /opt/devlab/lib/hello-repo.sh
# shellcheck source=/dev/null
source /opt/devlab/lib/sectools.sh

STATE=/var/lib/devlab/8.7-sops-age

devlab_ci_reset
devlab_sectools_ci
rm -rf "$STATE" /home/learner/secrets /home/learner/.config/sops
install -d -m 700 "$STATE"
dir=$(mktemp -d)
trap 'rm -rf "$dir"' EXIT
repo=$dir/hello

# While the registry is still public: the first image, running in production.
devlab_hello_files "$repo"
devlab_hello_workflow "$repo" image
devlab_hello_publish "$repo" REGISTRY_TOKEN "$(devlab_hello_registry_token pipeline)"
sha=$(git -C "$repo" rev-parse HEAD)
echo "Waiting for the first image..."
if [ "$(devlab_hello_run "$sha" 180 push)" != success ]; then
  echo "The first run of the pipeline failed." >&2
  exit 1
fi
devlab_hello_environments "ci:3000/acme/hello:$sha" production

# The cluster's own login for the registry: a member of acme who may read packages, nothing else.
devlab_gitea admin user create --username puller --email puller@ci.invalid \
  --random-password --must-change-password=false >/dev/null
team=$(devlab_gitea_api POST /orgs/acme/teams '{"name":"cluster","permission":"read",
  "units":["repo.packages"],"includes_all_repositories":true}' | jq -r .id)
devlab_gitea_api PUT "/teams/$team/members/puller"
TOKEN=$(devlab_gitea admin user generate-access-token --username puller --token-name cluster \
  --scopes read:package --raw)
(umask 077 && printf '%s' "$TOKEN" >"$STATE/token")

# What the old admin did by hand.
kubectl -n production create secret docker-registry registry --docker-server=ci:3000 \
  --docker-username=puller --docker-password="$TOKEN" >/dev/null
kubectl -n production patch deployment hello --type merge \
  -p '{"spec":{"template":{"spec":{"imagePullSecrets":[{"name":"registry"}]}}}}' >/dev/null
install -d -o learner -g learner -m 700 /home/learner/secrets
(umask 077 && cat >/home/learner/secrets/registry.env) <<FILE
# The cluster's login for the registry. I made the Secret "registry" from this by hand.
# Good luck! (the old admin)
REGISTRY=ci:3000
REGISTRY_USER=puller
REGISTRY_TOKEN=$TOKEN
FILE
chown learner:learner /home/learner/secrets/registry.env

# A package in Gitea is as visible as its owner: with a private organization, the registry (and the
# repository) of acme open only for its members.
devlab_gitea_api PATCH /orgs/acme '{"visibility":"private"}' >/dev/null

(umask 077 && age-keygen -o "$STATE/nodira.key" 2>/dev/null)
install -d "$repo/keys"
cat >"$repo/keys/nodira.pub" <<FILE
# Nodira's public key for age. Encrypt for me with it. The private half stays on my laptop.
$(age-keygen -y "$STATE/nodira.key")
FILE
devlab_hello_commit "$repo" "My public key" Nodira
cat >>"$repo/.github/workflows/ci.yml" <<'FILE'

  deploy:
    needs: image
    if: github.ref == 'refs/heads/main'
    runs-on: ubuntu-latest
    env:
      KUBECONFIG: ./kubeconfig
    steps:
      - run: install -m 600 /dev/null kubeconfig && echo "$LOGIN" > kubeconfig
        env:
          LOGIN: ${{ secrets.KUBECONFIG }}
      - run: kubectl -n production set image deployment/hello hello=ci:3000/acme/hello:${{ github.sha }}
      - run: kubectl -n production rollout status deployment/hello --timeout=90s
FILE
devlab_hello_commit "$repo" "Deploy every commit to production" Sam
devlab_gitea_git "$repo" push -q "$DEVLAB_GITEA_URL/$DEVLAB_HELLO" main
sudo -iu learner git -C /home/learner/hello pull -q

# This run also shows that the cluster gets into the private registry.
echo "Waiting for the pipeline to deploy from the private registry..."
if [ "$(devlab_hello_run "$(git -C "$repo" rev-parse HEAD)" 240 push)" != success ]; then
  echo "The pipeline could not deploy from the private registry." >&2
  exit 1
fi
echo "Lab ready: production runs from a private registry, with a login that is written down nowhere in Git."
