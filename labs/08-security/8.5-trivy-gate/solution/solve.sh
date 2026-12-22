#!/usr/bin/env bash
# Lab 8.5: a scan between build and push, and the base image as it was: nothing but the program.
set -euo pipefail
sudo -iu learner bash -euo pipefail <<'LEARNER'
cd ~/hello
git switch -q main
git pull -q
if ! grep -q 'trivy image' .github/workflows/ci.yml; then
  sed -i '/^      - run: docker build /a\      - run: trivy image --exit-code 1 --severity HIGH,CRITICAL --ignore-unfixed "$IMAGE"' \
    .github/workflows/ci.yml
fi
sed -i -e '/^# On Alpine/d' -e 's/^FROM alpine:3\.18\.0$/FROM scratch/' Dockerfile
if ! git diff --quiet; then
  git commit -qam "Scan every image before the push; back to an empty base image"
  git push -q
fi
LEARNER
