#!/usr/bin/env bash
# Lab 8.6: the list, the rotation (what the web page does as deployer) and the gate, by pull request.
set -euo pipefail
# shellcheck source=/dev/null
source /opt/devlab/lib/hello-repo.sh

sudo -iu learner bash -euo pipefail <<'LEARNER'
cd ~/hello
git switch -q main
git pull -q
# In a copy without files: the .gitleaksignore of an earlier run would hide the fake. gitleaks also
# reads the one of the current folder.
copy=$(mktemp -d)
git clone -q --bare . "$copy"
(cd "$copy" && gitleaks git --no-banner --log-level error --exit-code 0 --report-format json \
  --report-path /tmp/leaks.json .)
rm -rf "$copy"
jq -r '.[] | "\(.Commit) \(.File) \(.RuleID)"' /tmp/leaks.json >~/answers/leaks.txt
LEARNER

# Rotate: the password first, then every token of deployer, then a new token for the pipeline.
new=$(openssl rand -hex 16)
devlab_gitea admin user change-password --username deployer --password "$new" \
  --must-change-password=false >/dev/null
as_deployer() { curl -fsS -m 30 -K <(printf 'user = "deployer:%s"\n' "$new") -H 'Content-Type: application/json' "$@"; }
API=$DEVLAB_GITEA_URL/api/v1
for id in $(as_deployer "$API/users/deployer/tokens" | jq -r '.[].id'); do
  as_deployer -X DELETE "$API/users/deployer/tokens/$id"
done
token=$(as_deployer "$API/users/deployer/tokens" -d '{"name":"pipeline-new","scopes":["write:package"]}' | jq -r .sha1)
devlab_hello_secret REGISTRY_TOKEN "$token"

sudo -iu learner bash -euo pipefail <<'LEARNER'
api() { curl -fsS -u learner:learner-devlab -H 'Content-Type: application/json' "$@"; }
REPO=http://ci:3000/api/v1/repos/acme/hello
cd ~/hello
if ! grep -q '^  secrets:' .github/workflows/ci.yml; then
  git switch -q -c secrets-gate
  cat >>.github/workflows/ci.yml <<'YAML'

  secrets:
    if: github.event_name == 'pull_request'
    runs-on: ubuntu-latest
    steps:
      - uses: actions/checkout@v7
        with:
          fetch-depth: 0
      - run: gitleaks git --redact --log-opts="origin/${{ github.base_ref }}..HEAD" .
YAML
  jq -r '.[] | select(.File == "mask_test.go") | .Fingerprint' /tmp/leaks.json >.gitleaksignore
  git add .gitleaksignore .github
  git commit -qm "Scan every pull request for secrets"
  git push -q origin secrets-gate
  number=$(api "$REPO/pulls" -d '{"title":"Scan for secrets","head":"secrets-gate","base":"main"}' | jq .number)
  echo "Waiting for the pipeline, then merging pull request $number..."
  for _ in $(seq 60); do
    if api -X POST "$REPO/pulls/$number/merge" -d '{"Do":"merge"}' 2>/dev/null; then break; fi
    sleep 2
  done
  api "$REPO/pulls/$number" | jq -e .merged >/dev/null
  git switch -q main
  git pull -q
fi
# Settings -> Branches -> main
api -X PATCH "$REPO/branch_protections/main" \
  -d '{"status_check_contexts":["ci / test (pull_request)","ci / secrets (pull_request)"]}' >/dev/null
rm -f /tmp/leaks.json
LEARNER
