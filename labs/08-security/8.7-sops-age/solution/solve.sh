#!/usr/bin/env bash
# Lab 8.7: key, rules, the encrypted Secret, the CI secret (the API call is the web page's form) and two
# steps in the job deploy.
set -euo pipefail
sudo -iu learner bash -euo pipefail <<'LEARNER'
cd ~/hello
git switch -q main
git pull -q
if [ ! -s ~/secrets/ci.key ]; then age-keygen -o ~/secrets/ci.key 2>/dev/null; fi
jq -Rs '{data: .}' ~/secrets/ci.key |
  curl -fsS -u learner:learner-devlab -X PUT -H 'Content-Type: application/json' --data-binary @- \
    http://ci:3000/api/v1/repos/acme/hello/actions/secrets/SOPS_AGE_KEY

if [ ! -e .sops.yaml ]; then
  cat >.sops.yaml <<YAML
creation_rules:
  - path_regex: ^k8s/.*\.yaml$
    encrypted_regex: ^(data|stringData)$
    age: $(age-keygen -y ~/secrets/ci.key),$(grep '^age1' keys/nodira.pub)
YAML
  mkdir -p k8s
  . ~/secrets/registry.env
  kubectl -n production create secret docker-registry registry --docker-server="$REGISTRY" \
    --docker-username="$REGISTRY_USER" --docker-password="$REGISTRY_TOKEN" --dry-run=client -o yaml >k8s/registry.yaml
  sops encrypt -i k8s/registry.yaml
fi
if ! grep -q SOPS_AGE_KEY .github/workflows/ci.yml; then
  sed -i -e '/^      - run: install -m 600 /i\      - uses: actions/checkout@v7' \
    -e '/^      - run: kubectl -n production set image /i\
      - run: sops decrypt k8s/registry.yaml | kubectl apply -f -\
        env:\
          SOPS_AGE_KEY: ${{ secrets.SOPS_AGE_KEY }}' .github/workflows/ci.yml
fi
git add .sops.yaml k8s .github
git diff --cached --quiet || { git commit -qm "The registry login comes from Git, encrypted"; git push -q; }
LEARNER
