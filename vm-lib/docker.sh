#!/usr/bin/env bash
# devlab Docker helpers, installed at /opt/devlab/lib/docker.sh in every VM (decisions D27, D28,
# D31). The `docker` VM's cloud-init (vms/docker-cloud-init.yaml) runs devlab_docker_install and
# devlab_docker_pull_all, so Docker Engine and the base images are part of the `clean` snapshot.
#
# Everything comes from official sources: Docker's apt repository (key checked by fingerprint) and
# Docker Official Images pulled by index digest, from Docker Hub or, if that fails, from Docker's
# mirror on ECR Public. No credentials; devlab redistributes nothing.
# Every step returns on failure by itself, so the helpers are safe in `if` / `||` too.

# shellcheck source=/dev/null
source "$(dirname "${BASH_SOURCE[0]}")/apt.sh"

# Docker's release key (https://docs.docker.com/engine/install/ubuntu/), checked after download.
DEVLAB_DOCKER_KEY_URL=https://download.docker.com/linux/ubuntu/gpg
DEVLAB_DOCKER_KEY_FPR=9DC858229FC7DD38854AE2D88D81803C0EBFCD88
DEVLAB_DOCKER_KEYRING=/etc/apt/keyrings/docker.asc
DEVLAB_DOCKER_SOURCES=/etc/apt/sources.list.d/docker.sources

# Pinned packages (newest stable on 2026-12-10). Bump by PR, all together (D27).
DEVLAB_DOCKER_VERSION="5:29.10.1-1~ubuntu.24.04~noble"
DEVLAB_CONTAINERD_VERSION="2.4.2-4~ubuntu.24.04~noble"
DEVLAB_BUILDX_VERSION="0.39.1-1~ubuntu.24.04~noble"
DEVLAB_COMPOSE_VERSION="5.8.1-1~ubuntu.24.04~noble"

# Pinned base images: "<local tag> <multi-arch index digest>" (D28). The one place to bump them.
DEVLAB_DOCKER_IMAGES=(
  "alpine:3.25 sha256:69447917796609cfd4bc55d0e4989e311549510ca3c5ee4eb768e25dce5f78bc"
  "nginx:1.30-alpine sha256:f0727776f9401cbf050049551a438f4a5343b007220b14c9432af54a0bb9a849"
  "eclipse-temurin:21-jre-noble sha256:d8c4be3c3bfbb003cf84ce7ad32dd73533cee8f21bd8a0a1f9a38eaddcdfd443"
  "maven:3.9-eclipse-temurin-21-noble sha256:99e61abcff91a9b1333463bd8451fb18495d6eba9250ac66a338b518f8278320"
  "python:3.13-slim sha256:168d3a5d10f2152f8e8d77b6843ac82c22a846cfefeef7afdf9aa630404e82a7"
  "postgres:17-alpine sha256:cc4e2396139bef278ab10859a6c70354cdf388d845381a01ca0aadce12f104c0"
  "redis:8-alpine sha256:2bde1a2433be5f310d1be735ac9024348caee9e03de84e20f17bc324d8c04177"
  "registry:3 sha256:66d78699d82f4e3d727920a71d4eea2fca96629a9179a92e3e5374c93283fdf5"
)

# Where pinned images come from, in order (D28): Docker Hub, then Docker's mirror on ECR Public.
DEVLAB_DOCKER_REGISTRIES=("docker.io/library" "public.ecr.aws/docker/library")
# A pull that receives less than this in 60 s is stopped and the other registry tried (~0.7 Mbit/s).
DEVLAB_DOCKER_MIN_BYTES=$((5 * 1024 * 1024))
# containerd's in-progress downloads (containerd image store).
DEVLAB_DOCKER_INGEST=/var/lib/containerd/io.containerd.content.v1.content/ingest

# Label on everything a check creates, so devlab_check_cleanup finds it (D31).
DEVLAB_CHECK_LABEL=dev.devlab.check
DEVLAB_CHECK_TMP=/var/tmp/devlab-check

# ---------------------------------------------------------------------------------------------
# Install

# devlab_docker_repo: Docker's apt key (refused unless its fingerprint is Docker's) and a deb822
# source that trusts only that key.
devlab_docker_repo() {
  local tmp fpr arch codename
  tmp=$(mktemp -d) || return 1
  if ! curl -fsSL --proto '=https' --proto-redir '=https' --retry 3 --connect-timeout 20 \
    --max-time 120 -o "$tmp/docker.asc" "$DEVLAB_DOCKER_KEY_URL"; then
    rm -rf "$tmp"
    echo "devlab: could not download Docker's apt key" >&2
    return 1
  fi
  # Primary key fingerprints only (a "fpr" right after a "pub"); subkeys belong to their primary.
  fpr=$(GNUPGHOME="$tmp" gpg --batch --quiet --with-colons --show-keys "$tmp/docker.asc" 2>/dev/null |
    awk -F: '$1 == "pub" { p = 1; next } p && $1 == "fpr" { print $10; p = 0 }')
  if [ "$fpr" != "$DEVLAB_DOCKER_KEY_FPR" ]; then
    rm -rf "$tmp"
    echo "devlab: Docker's apt key has fingerprint '${fpr:-none}', expected $DEVLAB_DOCKER_KEY_FPR; refusing it" >&2
    return 1
  fi
  if ! install -d -m 755 /etc/apt/keyrings ||
    ! install -m 644 "$tmp/docker.asc" "$DEVLAB_DOCKER_KEYRING"; then
    rm -rf "$tmp"
    return 1
  fi
  rm -rf "$tmp"
  arch=$(dpkg --print-architecture) || return 1
  # shellcheck source=/dev/null
  codename=$(. /etc/os-release && echo "${UBUNTU_CODENAME:-$VERSION_CODENAME}") || return 1
  cat >"$DEVLAB_DOCKER_SOURCES" <<EOF || return 1
Types: deb
URIs: https://download.docker.com/linux/ubuntu
Suites: $codename
Components: stable
Architectures: $arch
Signed-By: $DEVLAB_DOCKER_KEYRING
EOF
  chmod 644 "$DEVLAB_DOCKER_SOURCES"
}

# devlab_docker_install: Docker Engine, CLI, containerd, Buildx and Compose at the pinned versions,
# started now and at boot; `learner` joins the `docker` group. The .deb files stay in apt's cache
# (D21), so lab 3.8's reinstall needs no download while the pins are the newest.
devlab_docker_install() {
  devlab_docker_repo || return 1
  devlab_apt_keep_debs || return 1
  local attempt
  for attempt in 1 2 3; do
    if apt-get update "${DEVLAB_APT_OPTS[@]}" &&
      DEBIAN_FRONTEND=noninteractive apt-get install -y "${DEVLAB_APT_OPTS[@]}" \
        "docker-ce=$DEVLAB_DOCKER_VERSION" \
        "docker-ce-cli=$DEVLAB_DOCKER_VERSION" \
        "docker-ce-rootless-extras=$DEVLAB_DOCKER_VERSION" \
        "containerd.io=$DEVLAB_CONTAINERD_VERSION" \
        "docker-buildx-plugin=$DEVLAB_BUILDX_VERSION" \
        "docker-compose-plugin=$DEVLAB_COMPOSE_VERSION"; then
      break
    fi
    echo "devlab: Docker install failed (attempt $attempt of 3)" >&2
    if [ "$attempt" -eq 3 ]; then
      return 1
    fi
    sleep $((attempt * 30))
  done
  systemctl enable --now containerd.service docker.service || return 1
  if id learner >/dev/null 2>&1; then
    usermod -aG docker learner || return 1
  fi
  docker version --format 'devlab: Docker {{.Server.Version}} ready'
}

# ---------------------------------------------------------------------------------------------
# Images

# devlab_docker_images: the pinned list, one "<tag> <digest>" per line.
devlab_docker_images() {
  printf '%s\n' "${DEVLAB_DOCKER_IMAGES[@]}"
}

# devlab_docker_fetch <registry/name@digest>: `docker pull` that gives up when the download
# crawls: less than DEVLAB_DOCKER_MIN_BYTES received in a 60-second window (counted on the
# default-route interface). Seen in the spike: Docker Hub's blob CDN at ~40 KB/s from one home
# network while ECR Public ran at full speed. Stopping the client cancels the pull in the daemon.
devlab_docker_fetch() {
  local ref=$1 dev pid before now secs=0
  dev=$(devlab_default_dev)
  docker pull -q "$ref" >/dev/null &
  pid=$!
  if [ -z "$dev" ] || [ ! -r "/sys/class/net/$dev/statistics/rx_bytes" ]; then
    wait "$pid"
    return
  fi
  before=$(cat "/sys/class/net/$dev/statistics/rx_bytes")
  while kill -0 "$pid" 2>/dev/null; do
    sleep 1
    secs=$((secs + 1))
    if [ "$secs" -ge 60 ]; then
      now=$(cat "/sys/class/net/$dev/statistics/rx_bytes")
      # Only while containerd still has downloads open: unpacking a large layer at the end of a
      # healthy pull uses no network.
      if [ $((now - before)) -lt "$DEVLAB_DOCKER_MIN_BYTES" ] &&
        [ -n "$(find "$DEVLAB_DOCKER_INGEST" -mindepth 1 -maxdepth 1 2>/dev/null | head -n 1)" ]; then
        echo "devlab: $ref is downloading too slowly, giving up on this registry for now" >&2
        kill "$pid" 2>/dev/null
        wait "$pid" 2>/dev/null
        return 1
      fi
      before=$now
      secs=0
    fi
  done
  wait "$pid"
}

# devlab_docker_pull <name:tag> <sha256:index digest>
# Pulls name@digest (Docker Hub, else ECR Public; a digest is the same content wherever it comes
# from), tags it name:tag and removes the extra by-digest name. Does nothing when name:tag already
# is that image, and only re-tags (no network) when the image is still there under another name.
# Fails, leaving no tag, if neither registry has the digest.
devlab_docker_pull() {
  local ref=$1 digest=$2 name src="" repo attempt
  name=${ref%:*}
  if [ "$(docker image inspect -f '{{.Id}}' "$ref" 2>/dev/null)" = "$digest" ]; then
    return 0
  fi
  # Under the containerd image store an image's ID is its index digest.
  if docker image inspect "$digest" >/dev/null 2>&1; then
    docker tag "$digest" "$ref" || return 1
    [ "$(docker image inspect -f '{{.Id}}' "$ref" 2>/dev/null)" = "$digest" ]
    return
  fi
  for attempt in 1 2 3; do
    for repo in "${DEVLAB_DOCKER_REGISTRIES[@]}"; do
      if devlab_docker_fetch "$repo/$name@$digest"; then
        src="$repo/$name@$digest"
        break 2
      fi
      # Failed or crawling: the rest of this run (cloud-init pulls 8 images) asks the other
      # registry first, so a slow Docker Hub costs one stall window, not one per image.
      if [ "$repo" = "${DEVLAB_DOCKER_REGISTRIES[0]}" ]; then
        DEVLAB_DOCKER_REGISTRIES=("${DEVLAB_DOCKER_REGISTRIES[1]}" "${DEVLAB_DOCKER_REGISTRIES[0]}")
      fi
    done
    if [ "$attempt" -lt 3 ]; then
      echo "devlab: pull of $ref failed (attempt $attempt of 3), retrying" >&2
      sleep $((attempt * 10))
    fi
  done
  if [ -z "$src" ]; then
    echo "devlab: could not pull $ref ($digest) from Docker Hub or ECR Public" >&2
    return 1
  fi
  docker tag "$src" "$ref" || return 1
  # Drop the extra by-digest name, so `docker image ls` shows each image once. Not with
  # `docker image rm`: under the containerd store, removing docker.io/library/<name>@<digest> also
  # untags <name>:<tag> on that digest (seen in the spike). containerd's own client removes only
  # that one name; Docker keeps its images in containerd's "moby" namespace.
  ctr -n moby images rm "$src" >/dev/null || return 1
  [ "$(docker image inspect -f '{{.Id}}' "$ref" 2>/dev/null)" = "$digest" ]
}

# devlab_docker_pull_all: every pinned image (cloud-init, and setups after devlab_docker_reset).
devlab_docker_pull_all() {
  local ref digest
  while read -r ref digest; do
    devlab_docker_pull "$ref" "$digest" || return 1
  done < <(devlab_docker_images)
  echo "devlab: base images ready"
}

# devlab_docker_reset: for setup scripts. Removes every container, volume, user network and build
# cache entry and every image that isn't a pinned one; pulls a pinned image again if it is missing
# or its tag points elsewhere. Afterwards the VM's Docker state is the `clean` one.
devlab_docker_reset() {
  local id repo tag pinned
  pinned=$(devlab_docker_images) || return 1
  docker ps -aq | xargs -r docker rm -f -v >/dev/null || return 1
  docker volume prune -a -f >/dev/null || return 1
  docker network prune -f >/dev/null || return 1
  docker buildx rm --all-inactive --force >/dev/null 2>&1 || true
  # Pinned tags first: one the learner moved goes back to the pinned image while that image still
  # has another name (no download); one they deleted is pulled again.
  devlab_docker_pull_all >/dev/null || return 1
  while read -r id repo tag; do
    if [ "$repo" != "<none>" ] && [ "$tag" != "<none>" ]; then
      # A pinned tag on its pinned digest stays; anything else is only untagged here.
      if grep -qxF "$repo:$tag $id" <<<"$pinned"; then
        continue
      fi
      docker image rm "$repo:$tag" >/dev/null || return 1
    elif [ "$repo" != "<none>" ]; then
      # A by-digest name. "<name>@<digest>" of a pinned image's own name stays: removing it
      # would untag the pinned tag too.
      if awk -v r="$repo" -v i="$id" '{ split($1, a, ":"); if (a[1] == r && $2 == i) f = 1 }
        END { exit !f }' <<<"$pinned"; then
        continue
      fi
      docker image rm "$repo@$id" >/dev/null || return 1
    elif ! grep -qF " $id" <<<"$pinned"; then
      docker image rm -f "$id" >/dev/null || return 1
    fi
  done < <(docker image ls -a --no-trunc --format '{{.ID}} {{.Repository}} {{.Tag}}')
  docker builder prune -a -f >/dev/null
}

# ---------------------------------------------------------------------------------------------
# Check helpers (D31). A check script: `source /opt/devlab/lib/docker.sh; devlab_check_trap`.

# devlab_default_dev: the network interface of the default route (eth0 under HCS, ens3 or similar
# under QEMU).
devlab_default_dev() {
  ip -4 route show default | awk '{ for (i = 1; i < NF; i++) if ($i == "dev") { print $(i + 1); exit } }'
}

# devlab_vm_address: the VM's IPv4 address on the interface with the default route (not docker0).
devlab_vm_address() {
  local dev
  dev=$(devlab_default_dev)
  [ -n "$dev" ] || return 1
  ip -4 -o addr show dev "$dev" scope global | awk '{ split($4, a, "/"); print a[1]; exit }'
}

# devlab_check_name <lab>: a fresh name for something the check creates: devlab-check-<lab>-<random>.
devlab_check_name() {
  printf 'devlab-check-%s-%s\n' "$1" "$(tr -dc 'a-z0-9' </dev/urandom | head -c 8)"
}

# devlab_check_container <name> [docker run options...] <image> [command...]
# Starts a detached throwaway container with the check label (removed by devlab_check_cleanup).
devlab_check_container() {
  local name=$1
  shift
  docker run -d --name "$name" --label "$DEVLAB_CHECK_LABEL=1" "$@" >/dev/null
}

# devlab_container_ip <container>: its address on the default bridge (or first network).
devlab_container_ip() {
  docker inspect -f '{{range .NetworkSettings.Networks}}{{.IPAddress}} {{end}}' "$1" 2>/dev/null |
    awk '{ print $1 }'
}

# devlab_wait_http <url> <seconds>: true once the URL answers with a 2xx/3xx.
devlab_wait_http() {
  local url=$1 secs=${2:-60}
  for _ in $(seq "$secs"); do
    if curl -fs -m 5 -o /dev/null "$url"; then
      return 0
    fi
    sleep 1
  done
  return 1
}

# devlab_image_has_base <image> <base image>: the image's first layers are the base's layers
# ("built FROM base"), read from Docker, not from a Dockerfile.
devlab_image_has_base() {
  local img base
  img=$(docker image inspect -f '{{json .RootFS.Layers}}' "$1" 2>/dev/null) || return 1
  base=$(docker image inspect -f '{{json .RootFS.Layers}}' "$2" 2>/dev/null) || return 1
  jq -en --argjson i "$img" --argjson b "$base" \
    '($b | length) > 0 and ($i | length) >= ($b | length) and $i[0:($b | length)] == $b' >/dev/null
}

# devlab_image_files <image>: every path in the image's filesystem, one per line (docker create +
# export, so it works for images without a shell).
devlab_image_files() {
  local c rc
  c=$(docker create --label "$DEVLAB_CHECK_LABEL=1" "$1" devlab-no-command 2>/dev/null) || return 1
  docker export "$c" | tar -t
  rc=${PIPESTATUS[0]}${PIPESTATUS[1]}
  docker rm -f -v "$c" >/dev/null 2>&1
  [ "$rc" = 00 ]
}

# devlab_check_tmpdir: a temp folder for the check (removed by devlab_check_cleanup).
devlab_check_tmpdir() {
  install -d -m 700 "$DEVLAB_CHECK_TMP" && mktemp -d "$DEVLAB_CHECK_TMP/XXXXXXXX"
}

# devlab_check_cleanup: removes what checks created: labelled containers and volumes, images
# named devlab-check-*, the temp folders. Safe to call any time.
devlab_check_cleanup() {
  docker ps -aq --filter "label=$DEVLAB_CHECK_LABEL" | xargs -r docker rm -f -v >/dev/null 2>&1
  docker volume ls -q --filter "label=$DEVLAB_CHECK_LABEL" | xargs -r docker volume rm -f >/dev/null 2>&1
  # By name, never by ID: a check may tag a pinned image, and removing its ID would remove that.
  docker image ls --filter 'reference=devlab-check-*' --format '{{.Repository}}:{{.Tag}}' |
    xargs -r docker image rm >/dev/null 2>&1
  rm -rf "$DEVLAB_CHECK_TMP"
  return 0
}

# devlab_check_trap: run devlab_check_cleanup when the check script exits, however it exits.
devlab_check_trap() {
  trap devlab_check_cleanup EXIT
}
