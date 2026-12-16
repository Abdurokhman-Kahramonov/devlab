#!/usr/bin/env bash
# Lab 5.5: the Jenkinsfile, as the learner; then "Build Now" and "Release" on the web page, here
# through Jenkins' API.
set -euo pipefail
sudo -iu learner bash -euo pipefail <<'LEARNER'
cd ~/hello
git switch -q main
git pull -q
cat >Jenkinsfile <<'JENKINS'
pipeline {
  agent any
  environment {
    IMAGE = 'ci:3000/acme/hello'
  }
  stages {
    stage('Test') {
      steps {
        sh 'go vet ./...'
        sh 'go test ./...'
      }
    }
    stage('Image') {
      steps {
        sh 'CGO_ENABLED=0 go build -o hello .'
        sh 'docker build --build-arg VERSION=$GIT_COMMIT -t $IMAGE:$GIT_COMMIT .'
        withCredentials([usernamePassword(credentialsId: 'registry', usernameVariable: 'LOGIN', passwordVariable: 'TOKEN')]) {
          sh 'echo "$TOKEN" | docker login ci:3000 -u "$LOGIN" --password-stdin'
        }
        sh 'docker push $IMAGE:$GIT_COMMIT'
      }
    }
    stage('Release') {
      input {
        message 'Release this version?'
      }
      steps {
        sh 'docker tag $IMAGE:$GIT_COMMIT $IMAGE:released'
        sh 'docker push $IMAGE:released'
      }
    }
  }
}
JENKINS
git add Jenkinsfile
git diff --cached --quiet || { git commit -qm "A pipeline for Jenkins"; git push -q; }

jar=$(mktemp)
trap 'rm -f "$jar"' EXIT
J=http://ci:8080
jenkins() { curl -fsS -g -u learner:learner-devlab -b "$jar" -c "$jar" "$@"; }
crumb=$(jenkins "$J/crumbIssuer/api/json" | jq -r '.crumbRequestField + ": " + .crumb')
number=$(jenkins "$J/job/hello/api/json?tree=nextBuildNumber" | jq .nextBuildNumber)
jenkins -H "$crumb" -X POST "$J/job/hello/build?delay=0sec"
echo "Waiting for the question of build $number..."
for _ in $(seq 120); do
  page=$(jenkins "$J/job/hello/$number/input/" 2>/dev/null || true)
  id=$(sed -nE 's/.* action="([A-Za-z0-9]+)\/submit".*/\1/p' <<<"$page" | head -n 1)
  [ -z "$id" ] || break
  sleep 1
done
jenkins -H "$crumb" -X POST "$J/job/hello/$number/input/$id/proceedEmpty"
for _ in $(seq 60); do
  result=$(jenkins "$J/job/hello/$number/api/json?tree=result" | jq -r .result)
  [ "$result" = null ] || break
  sleep 1
done
echo "Build $number: $result"
[ "$result" = SUCCESS ]
LEARNER
