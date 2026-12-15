#!/usr/bin/env bash
# Lab 5.1: what a learner would do in ~/hello and on Gitea's web page, as the learner.
set -euo pipefail
sudo -iu learner bash -euo pipefail <<'LEARNER'
api() { curl -fsS -u learner:learner-devlab -H 'Content-Type: application/json' "$@"; }
REPO=http://ci:3000/api/v1/repos/acme/hello
cd ~/hello
git switch -q main
git pull -q
mkdir -p .github/workflows
cat >.github/workflows/ci.yml <<'YAML'
name: ci

on:
  pull_request:
  push:
    branches: [main]

jobs:
  test:
    runs-on: ubuntu-latest
    steps:
      - uses: actions/checkout@v7
      - run: go vet ./...
      - run: go test ./...
      - run: go build -o hello .
YAML
git add .github
git diff --cached --quiet || git commit -q -m "Test every change"
git push -q

# Settings -> Branches -> Add new rule
api "$REPO/branch_protections" -d '{"rule_name":"main","enable_push":false,
  "enable_status_check":true,"status_check_contexts":["ci / *"]}' >/dev/null

git switch -q friendly-greeting
git merge -q -m "Bring in the pipeline" main
sed -i 's/{"status":"GREAT"}/{"status":"UP"}/' main.go
go test ./...
git commit -qam "Keep the health answer: the load balancer reads it"
git push -q

echo "Waiting for the pipeline, then merging pull request 1..."
for _ in $(seq 60); do
  api -X POST "$REPO/pulls/1/merge" -d '{"Do":"merge"}' 2>/dev/null && break
  sleep 2
done
api "$REPO/pulls/1" | jq -e .merged >/dev/null
git switch -q main
git pull -q
LEARNER
