#!/usr/bin/env bash
# Lab 5.2: the token, the secret and the job, as the learner. The API calls are what the web page
# does under Settings -> Applications and (repository) Settings -> Actions -> Secrets.
set -euo pipefail
sudo -iu learner bash -euo pipefail <<'LEARNER'
api() { curl -fsS -u learner:learner-devlab -H 'Content-Type: application/json' "$@"; }
API=http://ci:3000/api/v1
api -X DELETE "$API/users/learner/tokens/pipeline" 2>/dev/null || true
token=$(api "$API/users/learner/tokens" -d '{"name":"pipeline","scopes":["write:package"]}' | jq -r .sha1)
api -X PUT "$API/repos/acme/hello/actions/secrets/REGISTRY_TOKEN" -d "{\"data\":\"$token\"}"

cd ~/hello
git switch -q main
git pull -q
if ! grep -q '^  image:' .github/workflows/ci.yml; then
  cat >>.github/workflows/ci.yml <<'YAML'

  image:
    needs: test
    if: github.ref == 'refs/heads/main'
    runs-on: ubuntu-latest
    env:
      IMAGE: ci:3000/acme/hello:${{ github.sha }}
    steps:
      - uses: actions/checkout@v7
      - run: CGO_ENABLED=0 go build -o hello .
      - run: docker build --build-arg VERSION=${{ github.sha }} -t "$IMAGE" .
      - run: echo "$TOKEN" | docker login ci:3000 -u learner --password-stdin
        env:
          TOKEN: ${{ secrets.REGISTRY_TOKEN }}
      - run: docker push "$IMAGE"
YAML
  git commit -qam "Build an image for every commit on main"
  git push -q
fi
LEARNER
