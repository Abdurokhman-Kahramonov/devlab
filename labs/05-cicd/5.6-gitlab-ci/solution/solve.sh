#!/usr/bin/env bash
# Lab 5.6: the pipeline, as the learner; the API call is the button "Run" of the job `production`.
set -euo pipefail
# shellcheck source=/dev/null
source /opt/devlab/lib/gitlab.sh
# The learner's own access token, for the API; on the web page that is Edit profile -> Access tokens.
learner=$(devlab_gitlab_api GET '/users?username=learner' | jq '.[0].id')
access=$(devlab_gitlab_api POST "/users/$learner/personal_access_tokens" \
  "{\"name\":\"solution\",\"scopes\":[\"api\"],\"expires_at\":\"$(date -d '+2 days' +%F)\"}")
trap 'devlab_gitlab_api DELETE "/personal_access_tokens/$(jq .id <<<"$access")"' EXIT
sudo -iu learner TOKEN="$(jq -r .token <<<"$access")" bash -euo pipefail <<'LEARNER'
cd ~/hello
git switch -q main
git pull -q
cat >.gitlab-ci.yml <<'YAML'
stages: [test, build, deploy]

# One pipeline per merge request and one per push to main; none for other branches.
workflow:
  rules:
    - if: $CI_PIPELINE_SOURCE == "merge_request_event"
    - if: $CI_COMMIT_BRANCH == "main"

test:
  stage: test
  script:
    - go vet ./...
    - go test ./...

build:
  stage: build
  rules:
    - if: $CI_COMMIT_BRANCH == "main"
  script:
    - CGO_ENABLED=0 go build -o hello .
  artifacts:
    paths: [hello]
    expire_in: 1 week

production:
  stage: deploy
  rules:
    - if: $CI_COMMIT_BRANCH == "main"
      when: manual
  script:
    - sudo deploy-hello hello "$CI_COMMIT_SHA"
YAML
git add .gitlab-ci.yml
git diff --cached --quiet || { git commit -qm "Test, build, deploy by hand"; git push -q; }

version=$(git rev-parse HEAD)
api() { curl -fsS -g -H "PRIVATE-TOKEN: $TOKEN" "$@"; }
API=http://gitlab/api/v4/projects/acme%2Fhello
echo "Waiting for the build..."
for _ in $(seq 90); do
  pipeline=$(api "$API/pipelines?sha=$version" | jq '.[0].id // empty')
  job=$([ -z "$pipeline" ] || api "$API/pipelines/$pipeline/jobs" |
    jq '.[] | select(.name == "production" and .status == "manual" ) | .id')
  built=$([ -z "$pipeline" ] || api "$API/pipelines/$pipeline/jobs" |
    jq -r '.[] | select(.name == "build") | .status')
  if [ -n "$job" ] && [ "$built" = success ]; then break; fi
  sleep 2
done
api -X POST "$API/jobs/$job/play" >/dev/null
echo "Waiting for production..."
for _ in $(seq 60); do
  curl -fs http://gitlab:8090/ 2>/dev/null | grep -q "$version" && exit 0
  sleep 2
done
echo "Production doesn't run $version." >&2
exit 1
LEARNER
