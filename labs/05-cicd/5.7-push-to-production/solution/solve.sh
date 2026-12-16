#!/usr/bin/env bash
# Lab 5.7: the four repairs, as the learner; the API calls are what the web page does.
set -euo pipefail
sudo -iu learner bash -euo pipefail <<'LEARNER'
api() { curl -fsS -u learner:learner-devlab -H 'Content-Type: application/json' "$@"; }
API=http://ci:3000/api/v1
# The token was deleted: a new one, in the same secret.
api -X DELETE "$API/users/learner/tokens/pipeline" 2>/dev/null || true
token=$(api "$API/users/learner/tokens" -d '{"name":"pipeline","scopes":["write:package"]}' | jq -r .sha1)
api -X PUT "$API/repos/acme/hello/actions/secrets/REGISTRY_TOKEN" -d "{\"data\":\"$token\"}"

cd ~/hello
git switch -q main
git pull -q
file=.github/workflows/deploy.yml
sed -i -e 's/branches: \[master\]/branches: [main]/' \
  -e '/# was red too often/d' -e 's/go test \.\/\.\.\. || true/go test .\/.../' \
  -e 's|hello=ci:3000/acme/hello:latest|hello=ci:3000/acme/hello:${{ github.sha }}|' "$file"
sed -i 's/{"status":"GREAT"}/{"status":"UP"}/' main.go
go test ./...
git diff --quiet || { git commit -qam "Repair the pipeline and the health answer"; git push -q; }
version=$(git rev-parse HEAD)
cat >~/answers/notes.md <<'NOTES'
1. No run after a push: the workflow listened to the branch master; now main.
2. Red tests didn't stop it: "go test || true"; removed, and /health answers UP again.
3. docker login: unauthorized. The token was deleted; new token in the secret REGISTRY_TOKEN.
4. Rollout never finished: the job deployed the tag latest, which nobody pushes; now the commit.
NOTES
echo "Waiting for production..."
for _ in $(seq 120); do
  curl -fs http://production/ | grep -q "$version" && exit 0
  sleep 2
done
echo "Production doesn't run $version." >&2
exit 1
LEARNER
