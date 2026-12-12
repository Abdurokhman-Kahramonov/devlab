#!/usr/bin/env bash
# Lab 3.7 check. Commands are single-quoted on purpose (they run later, in check()).
# Reads the registry's own HTTP API (D31). Under the containerd image store `docker build` makes
# an image index (platform manifest + attestation manifest) and the local image ID is the index
# digest, which the registry reports as Docker-Content-Digest after the push (spike (i)). The
# index is followed to this VM's platform for the layers, and the check reads the layer blobs to
# find the one holding shop.jar.
# shellcheck disable=SC2016
# shellcheck source=/dev/null
source /opt/devlab/lib/check.sh
# shellcheck source=/dev/null
source /opt/devlab/lib/docker.sh
devlab_check_trap

R=http://127.0.0.1:5000
ANSWER=/home/learner/answers/layers.txt
ACCEPT='application/vnd.oci.image.index.v1+json, application/vnd.docker.distribution.manifest.list.v2+json, application/vnd.oci.image.manifest.v1+json, application/vnd.docker.distribution.manifest.v2+json'
REG=$(docker container inspect registry 2>/dev/null | jq '.[0]' 2>/dev/null) || REG=null
[ -n "$REG" ] || REG=null
REGISTRY_IMAGE_ID=$(docker image inspect -f '{{.Id}}' registry:3 2>/dev/null || true)
LOCAL_ID=$(docker image inspect -f '{{.Id}}' shop:1.0 2>/dev/null || true)
PULLED_ID=$(docker image inspect -f '{{.Id}}' localhost:5000/shop:1.0 2>/dev/null || true)
ARCH=$(docker version -f '{{.Server.Arch}}' 2>/dev/null || true)
T=$(devlab_check_tmpdir)

# The tag's digest and the platform manifest's layers, from the registry.
DIGEST=
LAYERS=
JAR_LAYER=
if curl -fs -m 10 -H "Accept: $ACCEPT" -D "$T/headers" -o "$T/top.json" "$R/v2/shop/manifests/1.0"; then
  DIGEST=$(tr -d '\r' <"$T/headers" | sed -n 's/^[Dd]ocker-[Cc]ontent-[Dd]igest: *//p' | head -n 1)
  manifest=$T/top.json
  if jq -e '.manifests' "$T/top.json" >/dev/null 2>&1; then
    m=$(jq -r --arg a "$ARCH" 'first(.manifests[] | select(.platform.os == "linux" and .platform.architecture == $a) | .digest) // empty' "$T/top.json")
    manifest=
    if [ -n "$m" ] && curl -fs -m 10 -H "Accept: $ACCEPT" -o "$T/manifest.json" "$R/v2/shop/manifests/$m"; then
      manifest=$T/manifest.json
    fi
  fi
  if [ -n "$manifest" ]; then
    LAYERS=$(jq -r '.layers[].digest' "$manifest" 2>/dev/null)
    # The blob that lists shop.jar (tar detects gzip/zstd itself when reading a file).
    while read -r d; do
      [ -n "$d" ] || continue
      curl -fs -m 60 -o "$T/blob" "$R/v2/shop/blobs/$d" || continue
      if tar -tf "$T/blob" 2>/dev/null | grep -qE '(^|/)shop\.jar$'; then
        JAR_LAYER=$d
        break
      fi
    done <<<"$LAYERS"
    rm -f "$T/blob"
  fi
fi
LAYER_COUNT=$(grep -c . <<<"$LAYERS")
[ -n "$LAYERS" ] || LAYER_COUNT=
ANS_COUNT=$(sed -n 's/^[[:space:]]*layers[[:space:]]*=[[:space:]]*\([0-9]*\)[[:space:]]*$/\1/p' "$ANSWER" 2>/dev/null | head -n 1)
ANS_JAR=$(sed -n 's/^[[:space:]]*jar-layer[[:space:]]*=[[:space:]]*\(sha256:[0-9a-f]*\)[[:space:]]*$/\1/p' "$ANSWER" 2>/dev/null | head -n 1)
export REG REGISTRY_IMAGE_ID LOCAL_ID PULLED_ID DIGEST LAYER_COUNT JAR_LAYER ANS_COUNT ANS_JAR R

check "a container named registry is running from registry:3 (the image on the VM)" \
  'jq -e --arg id "$REGISTRY_IMAGE_ID" ".State.Running == true and .Image == \$id and \$id != \"\"" <<<"$REG"'
check "registry publishes port 5000 on 127.0.0.1 only" '
  jq -e "(.HostConfig.PortBindings[\"5000/tcp\"] // []) as \$b | (\$b | length) > 0
    and all(\$b[]; .HostIp == \"127.0.0.1\" and .HostPort == \"5000\")" <<<"$REG"'
if jq -e '(.HostConfig.PortBindings["5000/tcp"] // []) | any(.[]; .HostIp == "" or .HostIp == "0.0.0.0" or .HostIp == "::")' <<<"$REG" >/dev/null 2>&1; then
  info "Port 5000 is open on every VM address: anyone who reaches the VM can push and pull without a password. -p 127.0.0.1:5000:5000 keeps it on this machine."
fi
check "registry keeps its data in the named volume registry-data at /var/lib/registry" \
  'jq -e "any(.Mounts[]?; .Type == \"volume\" and .Name == \"registry-data\" and .Destination == \"/var/lib/registry\")" <<<"$REG"'
check "registry restarts by itself (restart policy unless-stopped)" \
  'jq -e ".HostConfig.RestartPolicy.Name | . == \"unless-stopped\" or . == \"always\"" <<<"$REG"'
check "the registry lists the repository shop with the tag 1.0" '
  curl -fs -m 10 "$R/v2/_catalog" | jq -e "any(.repositories[]?; . == \"shop\")" &&
  curl -fs -m 10 "$R/v2/shop/tags/list" | jq -e "any(.tags[]?; . == \"1.0\")"'
check "the registry holds exactly your shop:1.0 (its digest is the local image ID)" \
  'test -n "$DIGEST" && test "$DIGEST" = "$LOCAL_ID"'
check "localhost:5000/shop:1.0 was pulled back from the registry (same digest)" \
  'test -n "$PULLED_ID" && test "$PULLED_ID" = "$DIGEST"'
check "answers/layers.txt in your home folder has the right layer count (layers=)" \
  'test -n "$LAYER_COUNT" && test "$ANS_COUNT" = "$LAYER_COUNT"'
check "answers/layers.txt names the layer that holds shop.jar (jar-layer=), as the registry lists it" \
  'test -n "$JAR_LAYER" && test "$ANS_JAR" = "$JAR_LAYER"'
if [ -n "$ANS_JAR" ] && [ "$ANS_JAR" != "$JAR_LAYER" ] &&
  docker image inspect -f '{{json .RootFS.Layers}}' shop:1.0 2>/dev/null | grep -qF "\"$ANS_JAR\""; then
  info "$ANS_JAR is a diff ID from docker inspect: the digest of the layer unpacked. The registry stores layers compressed, so it lists other digests; read them from the manifest."
fi
finish
