#!/usr/bin/env bash
# devlab Docker helpers, installed at /opt/devlab/lib/docker.sh in every VM (decisions D27, D28,
# D31). The `docker` VM's cloud-init (vms/docker-cloud-init.yaml) runs devlab_docker_install and
# devlab_docker_pull_all, so Docker Engine and the base images are part of the `clean` snapshot.
#
# Everything comes from official sources: Docker's apt repository (key checked by fingerprint) and
# Docker Official Images pulled by index digest, from Docker Hub or, if that fails, from Docker's
# mirror on ECR Public. Other images name their own sources (Juice Shop, D67: Docker Hub, then
# mirror.gcr.io). No credentials; devlab redistributes nothing.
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
# Other images pass their own list to devlab_docker_pull (D67).
DEVLAB_DOCKER_REGISTRIES=("docker.io/library" "public.ecr.aws/docker/library")
# A pull that receives less than this in 60 s is stopped and the other registry tried (~0.7 Mbit/s).
DEVLAB_DOCKER_MIN_BYTES=$((5 * 1024 * 1024))
# containerd's in-progress downloads (containerd image store).
DEVLAB_DOCKER_INGEST=/var/lib/containerd/io.containerd.content.v1.content/ingest

# Label on everything a check creates, so devlab_check_cleanup finds it (D31).
# Exported: checks call the helpers below inside check's `bash -c` (with export -f).
export DEVLAB_CHECK_LABEL=dev.devlab.check
export DEVLAB_CHECK_TMP=/var/tmp/devlab-check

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
  # Inside `if`, so an unreadable key reaches the message and cleanup below even under set -e.
  if ! fpr=$(GNUPGHOME="$tmp" gpg --batch --quiet --with-colons --show-keys "$tmp/docker.asc" \
    2>/dev/null | awk -F: '$1 == "pub" { p = 1; next } p && $1 == "fpr" { print $10; p = 0 }'); then
    fpr=""
  fi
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

# devlab_docker_images [tag...]: the pinned list, one "<tag> <digest>" per line; with tags, only
# those (the k8s VM needs some of them). Fails for a tag that isn't pinned.
devlab_docker_images() {
  local tag
  if [ $# -eq 0 ]; then
    printf '%s\n' "${DEVLAB_DOCKER_IMAGES[@]}"
    return
  fi
  for tag in "$@"; do
    printf '%s\n' "${DEVLAB_DOCKER_IMAGES[@]}" | grep -F -- "$tag " || return 1
  done
}

# devlab_docker_fetch <registry/name@digest>: `docker pull` that gives up when the download
# crawls: less than DEVLAB_DOCKER_MIN_BYTES received in a 60-second window (counted on the
# default-route interface). Seen in the spike: Docker Hub's blob CDN at ~40 KB/s from one home
# network while ECR Public ran at full speed. Stopping the client cancels the pull in the daemon.
devlab_docker_fetch() {
  local ref=$1 dev pid before now secs=0 started
  started=$(date +%s)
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
      # Only while this pull still has downloads open: unpacking a large layer at the end of a
      # healthy pull uses no network. Ingest entries older than this pull (left by a pull that
      # was stopped earlier) don't count.
      if [ $((now - before)) -lt "$DEVLAB_DOCKER_MIN_BYTES" ] &&
        [ -n "$(find "$DEVLAB_DOCKER_INGEST" -mindepth 1 -maxdepth 2 -newermt "@$started" \
          2>/dev/null | head -n 1)" ]; then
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

# devlab_docker_pull <name:tag> <sha256:index digest> [source repository...]
# Source repositories (e.g. ghcr.io/k3s-io/k3s) are for images that aren't Docker Official Images.
# Pulls name@digest (Docker Hub, else ECR Public; a digest is the same content wherever it comes
# from), tags it name:tag and removes the extra by-digest name. Does nothing when name:tag already
# is that image, and only re-tags (no network) when the image is still there under another name.
# Fails, leaving no tag, if neither registry has the digest.
devlab_docker_pull() {
  local ref=$1 digest=$2 name src="" repo attempt
  local -a repos=("${@:3}")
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
    if [ $# -le 2 ]; then
      repos=("${DEVLAB_DOCKER_REGISTRIES[0]}/$name" "${DEVLAB_DOCKER_REGISTRIES[1]}/$name")
    fi
    for repo in "${repos[@]}"; do
      if devlab_docker_fetch "$repo@$digest"; then
        src="$repo@$digest"
        break 2
      fi
      # The first-choice registry failed or crawled: this loop still tries the other one next
      # (the list was expanded before the swap), and later pulls in the same shell start with
      # the other one (cloud-init pulls all 8 images in one shell), so a slow Docker Hub costs
      # one stall window, not one per image.
      if [ "$repo" = "${DEVLAB_DOCKER_REGISTRIES[0]}/$name" ]; then
        DEVLAB_DOCKER_REGISTRIES=("${DEVLAB_DOCKER_REGISTRIES[1]}" "${DEVLAB_DOCKER_REGISTRIES[0]}")
      fi
    done
    if [ "$attempt" -lt 3 ]; then
      echo "devlab: pull of $ref failed (attempt $attempt of 3), retrying" >&2
      sleep $((attempt * 10))
    fi
  done
  if [ -z "$src" ]; then
    echo "devlab: could not pull $ref ($digest) from any of its registries" >&2
    return 1
  fi
  docker tag "$src" "$ref" || return 1
  # Drop the extra by-digest name, so `docker image ls` shows each image once. Not with
  # `docker image rm`: under the containerd store, removing docker.io/library/<name>@<digest> also
  # untags <name>:<tag> on that digest (seen in the spike). containerd's own client removes only
  # that one name; Docker keeps its images in containerd's "moby" namespace. Cosmetic, so a
  # failure only warns.
  if ! ctr -n moby images rm "$src" >/dev/null 2>&1; then
    echo "devlab: warning: could not remove the extra name $src" >&2
  fi
  [ "$(docker image inspect -f '{{.Id}}' "$ref" 2>/dev/null)" = "$digest" ]
}

# devlab_docker_pull_all [tag...]: every pinned image, or only those tags (cloud-init, and setups
# after devlab_docker_reset).
# One that fails doesn't stop the others (a moved tag can still be put back from local content);
# returns 1 at the end if any failed.
# shellcheck disable=SC2120 # k8s.sh passes tags
devlab_docker_pull_all() {
  local ref digest list failed=0
  list=$(devlab_docker_images "$@") || return 1
  while read -r ref digest; do
    devlab_docker_pull "$ref" "$digest" || failed=1
  done <<<"$list"
  [ "$failed" = 0 ] || return 1
  echo "devlab: base images ready"
}

# devlab_docker_reset: for setup scripts. Removes every container, volume, user network and build
# cache entry and every image name that isn't a pinned tag on its pinned digest; pulls a pinned
# image again if it is missing or its tag points elsewhere. Afterwards the VM's Docker state is the
# `clean` one, and that is checked: returns 1 only if the final image list isn't exactly the
# pinned set.
devlab_docker_reset() {
  local id repo tag name pinned have
  pinned=$(devlab_docker_images) || return 1
  # A container Docker is already removing (`docker run --rm` that just ended) makes `docker rm`
  # fail with "removal ... already in progress"; wait for it instead of failing setup.
  local _
  for _ in $(seq 30); do
    # || true: under the callers' errexit a failed try must not end setup; the test decides.
    docker ps -aq | xargs -r docker rm -f -v >/dev/null 2>&1 || true
    [ -z "$(docker ps -aq)" ] && break
    sleep 1
  done
  [ -z "$(docker ps -aq)" ] || return 1
  docker volume prune -a -f >/dev/null || return 1
  docker network prune -f >/dev/null || return 1
  docker buildx rm --all-inactive --force >/dev/null 2>&1 || true
  # Pinned tags first: one the learner moved goes back to the pinned image while that image still
  # has another name (no download). Failures here are retried by the pull at the end.
  # shellcheck disable=SC2119 # no tags: all of them
  devlab_docker_pull_all >/dev/null 2>&1 || true
  # By-digest names ("nginx@sha256:..."): ctr removes exactly that one name. `docker image rm`
  # of such a name would also untag every tag on the same image, pinned ones included.
  # "moby-dangling@<digest>" is how Docker keeps an image whose last tag was moved away; for a
  # pinned digest it stays, so the final pull can re-tag it without a download.
  while read -r name; do
    case $name in
    moby-dangling@*) grep -qF " ${name#moby-dangling@}" <<<"$pinned" && continue ;;
    esac
    ctr -n moby images rm "$name" >/dev/null 2>&1 || true
  done < <(ctr -n moby images ls -q 2>/dev/null | grep -F '@sha256:')
  # Every other name that isn't a pinned tag on its pinned digest. Each removal may fail (an
  # earlier one can already have taken the name with it); the final check decides.
  while read -r id repo tag; do
    if [ "$repo" != "<none>" ] && [ "$tag" != "<none>" ]; then
      if ! grep -qxF "$repo:$tag $id" <<<"$pinned"; then
        docker image rm "$repo:$tag" >/dev/null 2>&1 || true
      fi
    elif ! grep -qF " $id" <<<"$pinned"; then
      docker image rm -f "$id" >/dev/null 2>&1 || true
    fi
  done < <(docker image ls -a --no-trunc --format '{{.ID}} {{.Repository}} {{.Tag}}' 2>/dev/null)
  docker builder prune -a -f >/dev/null 2>&1 || true
  # shellcheck disable=SC2119
  devlab_docker_pull_all >/dev/null || return 1
  # The result: exactly the pinned tags, each on its pinned digest, and no other image.
  have=$(docker image ls -a --no-trunc --format '{{.Repository}}:{{.Tag}} {{.ID}}') || return 1
  if [ "$(sort <<<"$have")" != "$(sort <<<"$pinned")" ]; then
    echo "devlab: Docker reset did not reach the pinned image set; images now:" >&2
    printf '%s\n' "$have" >&2
    return 1
  fi
}

# ---------------------------------------------------------------------------------------------
# Check helpers (D31). A check script starts with
#   source /opt/devlab/lib/check.sh; source /opt/devlab/lib/docker.sh; devlab_check_trap
# Everything a check creates carries DEVLAB_CHECK_LABEL or a devlab-check-* name, so
# devlab_check_cleanup finds it.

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
# Starts a detached throwaway container with the check label. --pull=never: the image must
# already be local (the learner's image or a pinned one); a check never downloads anything.
# Its anonymous volumes go with it; a named volume must come from devlab_check_volume.
devlab_check_container() {
  local name=$1
  shift
  docker run -d --pull=never --name "$name" --label "$DEVLAB_CHECK_LABEL=1" "$@" >/dev/null
}

# devlab_check_volume [name]: creates a volume with the check label and prints its name.
devlab_check_volume() {
  docker volume create --label "$DEVLAB_CHECK_LABEL=1" ${1:+"$1"}
}

# devlab_container_ip <container> [network]: the container's address on that network (default:
# Docker's default bridge, where check containers run). Fails if it has no address there.
devlab_container_ip() {
  local net=${2:-bridge} ip
  ip=$(docker inspect -f "{{with index .NetworkSettings.Networks \"$net\"}}{{.IPAddress}}{{end}}" \
    "$1" 2>/dev/null) || return 1
  [ -n "$ip" ] || return 1
  printf '%s\n' "$ip"
}

# devlab_wait_http <url> <seconds>: true once the URL answers with a 2xx/3xx within that time.
devlab_wait_http() {
  local url=$1 deadline=$((SECONDS + ${2:-60}))
  while :; do
    if curl -fs -m 5 -o /dev/null "$url"; then
      return 0
    fi
    [ "$SECONDS" -lt "$deadline" ] || return 1
    sleep 1
  done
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
# export, so it works for images without a shell). The whole list is read before anything is
# printed and the function fails if any part of that failed. Don't test "has no X" with
# `! devlab_image_files img | grep -q X`: that passes when the listing fails. Use
# devlab_image_lacks / devlab_image_contains, or capture the list first.
devlab_image_files() {
  local c list rc=0
  c=$(docker create --pull=never --label "$DEVLAB_CHECK_LABEL=1" "$1" devlab-no-command \
    2>/dev/null) || return 1
  list=$(set -o pipefail; docker export "$c" | tar -t) || rc=1
  docker rm -f -v "$c" >/dev/null 2>&1
  [ "$rc" = 0 ] || return 1
  # A reader that stops early (grep -q) must not turn a good listing into a failure.
  (trap '' PIPE; printf '%s\n' "$list") 2>/dev/null
  return 0
}

# devlab_image_contains <image> <grep -E pattern>: the listing worked and a path matches.
devlab_image_contains() {
  local list
  list=$(devlab_image_files "$1") || return 1
  grep -qE -- "$2" <<<"$list"
}

# devlab_image_lacks <image> <grep -E pattern>: the listing worked and no path matches.
devlab_image_lacks() {
  local list
  list=$(devlab_image_files "$1") || return 1
  ! grep -qE -- "$2" <<<"$list"
}

# devlab_check_tmpdir: a temp folder for the check (removed by devlab_check_cleanup).
devlab_check_tmpdir() {
  install -d -m 700 "$DEVLAB_CHECK_TMP" && mktemp -d "$DEVLAB_CHECK_TMP/XXXXXXXX"
}

# devlab_check_cleanup: removes what checks created: labelled containers (with their anonymous
# volumes) and labelled volumes, images named devlab-check-*, the temp folders. Safe to call any
# time. Build cache is left on purpose: BuildKit keys it by content, so a check's build of the
# learner's files adds the same entries the learner's own build would, and pruning would throw
# away the learner's cache (plan, D31).
devlab_check_cleanup() {
  docker ps -aq --filter "label=$DEVLAB_CHECK_LABEL" | xargs -r docker rm -f -v >/dev/null 2>&1
  docker volume ls -q --filter "label=$DEVLAB_CHECK_LABEL" | xargs -r docker volume rm -f >/dev/null 2>&1
  # By name, never by ID: a check may tag a pinned image, and removing its ID would remove that.
  docker image ls --filter 'reference=devlab-check-*' --format '{{.Repository}}:{{.Tag}}' |
    xargs -r docker image rm >/dev/null 2>&1
  rm -rf "$DEVLAB_CHECK_TMP"
  return 0
}

# devlab_check_trap: cleans up what an earlier, interrupted check left (the Module 2 pattern),
# then runs devlab_check_cleanup when the check script exits, however it exits. It REPLACES any
# EXIT trap set before it; a lab with its own cleanup (3.8 brings the stack back) sets one trap
# that does its own work and calls devlab_check_cleanup.
devlab_check_trap() {
  devlab_check_cleanup
  trap devlab_check_cleanup EXIT
}
