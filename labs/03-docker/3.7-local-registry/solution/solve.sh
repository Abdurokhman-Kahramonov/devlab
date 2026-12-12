#!/usr/bin/env bash
# Lab 3.7: run the registry, push shop:1.0, pull it back, read the manifest as a learner would.
set -euo pipefail

docker volume create registry-data >/dev/null
docker rm -f registry >/dev/null 2>&1 || true
docker run -d --name registry -p 127.0.0.1:5000:5000 -v registry-data:/var/lib/registry \
  --restart unless-stopped registry:3 >/dev/null
for _ in $(seq 30); do
  curl -fs http://127.0.0.1:5000/v2/ >/dev/null && break
  sleep 1
done

docker tag shop:1.0 localhost:5000/shop:1.0
docker push localhost:5000/shop:1.0
docker image rm localhost:5000/shop:1.0
docker pull localhost:5000/shop:1.0

R=http://127.0.0.1:5000/v2/shop
idx=$(curl -fs -H 'Accept: application/vnd.oci.image.index.v1+json' "$R/manifests/1.0")
arch=$(docker version -f '{{.Server.Arch}}')
m=$(jq -r --arg a "$arch" '.manifests[] | select(.platform.architecture == $a) | .digest' <<<"$idx")
layers=$(curl -fs -H 'Accept: application/vnd.oci.image.manifest.v1+json' "$R/manifests/$m" |
  jq -r '.layers[].digest')
jar=
for d in $layers; do
  # Listed into a variable first: `| grep -q` could end the pipe early (SIGPIPE under pipefail).
  list=$(curl -fs "$R/blobs/$d" | tar -tz)
  if grep -q 'shop\.jar$' <<<"$list"; then
    jar=$d
  fi
done
printf 'layers=%s\njar-layer=%s\n' "$(wc -l <<<"$layers")" "$jar" >/home/learner/answers/layers.txt
chown learner:learner /home/learner/answers/layers.txt
cat /home/learner/answers/layers.txt
