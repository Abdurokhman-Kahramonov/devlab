#!/usr/bin/env bash
# Lab 5.4: the job and the second workflow, as the learner; the API call is the button
# "Run workflow" on the web page.
set -euo pipefail
sudo -iu learner bash -euo pipefail <<'LEARNER'
api() { curl -fsS -u learner:learner-devlab -H 'Content-Type: application/json' "$@"; }
API=http://ci:3000/api/v1/repos/acme/hello
cd ~/hello
git switch -q main
git pull -q
if ! grep -q '^  staging:' .github/workflows/ci.yml; then
  cat >>.github/workflows/ci.yml <<'YAML'

  staging:
    needs: image
    if: github.ref == 'refs/heads/main'
    runs-on: ubuntu-latest
    env:
      KUBECONFIG: ./kubeconfig
    steps:
      - run: install -m 600 /dev/null kubeconfig && echo "$LOGIN" > kubeconfig
        env:
          LOGIN: ${{ secrets.KUBECONFIG }}
      - run: kubectl -n staging set image deployment/hello hello=ci:3000/acme/hello:${{ github.sha }}
      - run: kubectl -n staging rollout status deployment/hello --timeout=90s
      - run: timeout 30 sh -c 'until curl -fs http://staging/ | grep ${{ github.sha }}; do sleep 1; done'
YAML
fi
cat >.github/workflows/promote.yml <<'YAML'
name: promote
run-name: ${{ inputs.version }} to production

on:
  workflow_dispatch:
    inputs:
      version:
        description: The commit that goes to production
        required: true

concurrency: production

jobs:
  production:
    runs-on: ubuntu-latest
    env:
      KUBECONFIG: ./kubeconfig
      IMAGE: ci:3000/acme/hello:${{ inputs.version }}
    steps:
      - run: docker manifest inspect --insecure "$IMAGE"
      - run: install -m 600 /dev/null kubeconfig && echo "$LOGIN" > kubeconfig
        env:
          LOGIN: ${{ secrets.KUBECONFIG }}
      - run: kubectl -n production set image deployment/hello hello="$IMAGE"
      - run: kubectl -n production rollout status deployment/hello --timeout=90s
      - run: timeout 30 sh -c 'until curl -fs http://production/ | grep "$VERSION"; do sleep 1; done'
        env:
          VERSION: ${{ inputs.version }}
YAML
git add .github
git diff --cached --quiet || { git commit -qm "Deploy to staging, promote to production"; git push -q; }

version=$(git rev-parse HEAD)
echo "Waiting for staging..."
for _ in $(seq 90); do
  curl -fs http://staging/ | grep -q "$version" && break
  sleep 2
done
api "$API/actions/workflows/promote.yml/dispatches" -d "{\"ref\":\"main\",\"inputs\":{\"version\":\"$version\"}}"
echo "Waiting for production..."
for _ in $(seq 60); do
  curl -fs http://production/ | grep -q "$version" && exit 0
  sleep 2
done
echo "Production doesn't run $version." >&2
exit 1
LEARNER
