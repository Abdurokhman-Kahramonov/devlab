#!/usr/bin/env bash
# devlab security tools (Module 8, D60, D61), installed at /opt/devlab/lib/sectools.sh in every VM.
#
# - `ci` (8.5-8.7): Trivy with a pinned vulnerability database, gitleaks and SOPS from their makers'
#   GitHub releases (pinned by SHA-256), age from Ubuntu, and 8.5's old base images (pinned by
#   digest), all part of `clean` (vms/ci-cloud-init.yaml runs devlab_sectools_ci_provision). A `ci`
#   VM made by devlab 0.5/0.6 lacks them: 8.5-8.7's setups call devlab_sectools_ci, which downloads
#   what is missing at every Start and Reset and says how to make that go away (D65).
# - `lb`, `web1`, `web2`, `db` (8.1, 8.2, 8.8): nmap, fail2ban and wireguard-tools in apt's cache, not
#   installed (D21; their vms/*-cache-cloud-init.yaml run devlab_sectools_cache).
#
# Every download happens inside the VM and is checked against its pin; devlab redistributes nothing.
# Every install step looks first at what is there, so a second run changes nothing. Every step returns
# on failure by itself, so the helpers are safe in `if` / `||` too.

# shellcheck source=/dev/null
source "$(dirname "${BASH_SOURCE[0]}")/docker.sh"

# Module 2's VMs: in apt's cache only (D21). Setups and learners install them with devlab_apt_install
# or `apt install`.
DEVLAB_SECTOOLS_CACHE=(nmap fail2ban wireguard-tools)

# Pinned versions (2026-12-17). Bump by PR, all together with the database below (D60, D61).
#
# Trivy 0.77.0 (2026-12-01), an immutable GitHub release. Trivy's own release process was attacked in
# March 2026 (GHSA-69fq-xp46-6x23). Checked by hand on 2026-12-17 against that advisory (last updated
# 2026-03-30): it names the binary v0.69.4 (GitHub, deb, rpm, get.trivy.dev, images on GHCR, ECR and
# Docker Hub), the Docker Hub images 0.69.5 and 0.69.6, trivy-action < 0.35.0 and setup-trivy < 0.2.6;
# 0.77.0 is none of them and came out eight months later. Trivy's later advisories (GHSA-q3fv-x8vg-qqm4,
# GHSA-mcj4-mphf-j9ff, GHSA-8rc5-4fr6-64pw) are fixed in 0.72.0 and older. The SHA-256 below equal the
# release's trivy_0.77.0_checksums.txt and GitHub's own digest of each file, and `cosign verify-blob`
# accepts the checksum file's sigstore bundle, signed by aquasecurity/trivy's release workflow for the
# tag v0.77.0. devlab never uses trivy-action, setup-trivy or the aquasec/trivy image (D60).
# A bump repeats all of these checks.
DEVLAB_TRIVY_VERSION=0.77.0
DEVLAB_TRIVY_SHA256_amd64=c9504e6ff8184b91e8e7266c84ad8538f76347f1e5488e07cb083855883cd9a6
DEVLAB_TRIVY_SHA256_arm64=fd74c0251b136a68532f1cdbe38c3a52c2da1b4f11b0b81f643babfbc36ca595
# gitleaks 8.30.1 (2026-03-21); no advisory. SHA-256 = gitleaks_8.30.1_checksums.txt = GitHub's digest.
DEVLAB_GITLEAKS_VERSION=8.30.1
DEVLAB_GITLEAKS_SHA256_amd64=551f6fc83ea457d62a0d98237cbad105af8d557003051f41f3e7ca7b3f2470eb
DEVLAB_GITLEAKS_SHA256_arm64=e4a487ee7ccd7d3a7f7ec08657610aa3606637dab924210b3aee62570fb4b080
# SOPS 3.13.3 (2026-07-23): past every fixed SOPS advisory; GHSA-jgf3-f6rg-8x3h (a Vault token sent to
# the address an untrusted file names) is handled by SOPS_HC_VAULT_ALLOWLIST since 3.13.0, and nothing
# here has a Vault token. The file is the program itself; SHA-256 = sops-v3.13.3.checksums.txt =
# GitHub's digest.
DEVLAB_SOPS_VERSION=3.13.3
DEVLAB_SOPS_SHA256_amd64=e5bec3346a873ae91d871550f3e698c1aad962aff462a080e40f25fde17fef6b
DEVLAB_SOPS_SHA256_arm64=53b0abacd38ef1b12a66d6c100956691b9cefce018d91f81e73ddf7438b94d77

# Trivy's vulnerability database (D61), schema 2, the build of DEVLAB_TRIVY_DB_BUILT by the workflow of
# aquasecurity/trivy-db. That workflow pushes the same file, db.tar.gz (the layer below), to each
# registry with `oras push`, which adds the time to the manifest: so each registry has its own manifest
# digest for the same database. Sources in order: GitHub's registry, then Google's public mirror of
# Docker Hub's aquasec/trivy-db (Trivy's own first choice). The layer's SHA-256 is the pin that counts:
# it is the same from both. A bump reads both manifest digests of one build (the tags `2` at the same
# time, or the workflow's log) and checks that they name the same layer.
# 155 MB to download, 2.0 GB unpacked (trivy.db). Measured 2026-12-17: builds of four weeks and two
# months before were still served by both sources.
DEVLAB_TRIVY_DB_BUILT="2026-12-17 13:12 UTC (run 50048395554)"
DEVLAB_TRIVY_DB_SHA256=sha256:7692491aec87cf5df2b8e48a9b62384aad5b53bcb76f02d963f511802bb15925
DEVLAB_TRIVY_DB_SOURCES=(
  "ghcr.io/aquasecurity/trivy-db@sha256:862065ea682eb609960e8c4273d30a42c9ecceb898837c3708daff8b036cdada"
  "mirror.gcr.io/aquasec/trivy-db@sha256:23e3f1d996f3655f5bb42cdeb6046872cb06a50c1656053495a5386b5f5b283b"
)
DEVLAB_TRIVY_DB_MEDIATYPE=application/vnd.aquasec.trivy.db.layer.v1.tar+gzip
# A Trivy cache folder that holds only the database (db/trivy.db, db/metadata.json), read by everyone.
# Checks use it directly (devlab_trivy_scan); root, learner and the runner find it at ~/.cache/trivy/db.
DEVLAB_TRIVY_CACHE=/var/cache/devlab/trivy
export DEVLAB_TRIVY_CACHE

# 8.5's old base images: Docker Official Images, by index digest (read from Docker Hub's registry on
# 2026-12-17; ECR Public serves the same digests), pulled as D28. Their well-known, fixed HIGH/CRITICAL
# findings stay in every later database (D61). On the pinned database, offline: alpine:3.18.0 (the
# planted one) has 9, among them CVE-2022-48174 (busybox, CRITICAL) and CVE-2023-5363 (OpenSSL);
# alpine:3.16.0 has 13, six CVEs of them not in 3.18.0 (e.g. CVE-2022-37434, zlib, CRITICAL), so an
# ignore list made for the first doesn't hide the second.
# "<tag> <digest>"; the first one is the planted image.
DEVLAB_SECTOOLS_IMAGES=(
  "alpine:3.18.0 sha256:02bb6f428431fbc2809c5d1b41eab5a68350194fb508869a33cb1af4444c9b11"
  "alpine:3.16.0 sha256:686d8c9dfa6f3ccfc8230bc3178d23f84eeaf7e457f36f271ab1acc53015037c"
)
# And today's Alpine of Module 3, pinned in docker.sh: no HIGH/CRITICAL finding with a fix on the pinned
# database. A fix may use it, and the self-test below compares with it. The cluster's image setup on
# `ci` takes its local copy away after pushing it into the cluster's registry, so it is pulled here
# again.
DEVLAB_SECTOOLS_CLEAN=alpine:3.25

# ---------------------------------------------------------------------------------------------
# Downloads

# devlab_sectools_fetch <url> <sha256> <dest>: downloads <url> to <dest> and keeps it only if it has
# that SHA-256.
devlab_sectools_fetch() {
  local url=$1 sha=$2 dest=$3
  echo "Downloading ${url##*/}..."
  if ! curl -fsSL --proto '=https' --proto-redir '=https' --retry 3 --connect-timeout 20 \
    --speed-limit 1000 --speed-time 60 --max-time 900 -o "$dest" "$url"; then
    rm -f "$dest"
    echo "devlab: could not download $url" >&2
    return 1
  fi
  if ! echo "$sha  $dest" | sha256sum -c --quiet - >/dev/null 2>&1; then
    rm -f "$dest"
    echo "devlab: ${url##*/} does not match its pinned SHA-256; refusing it" >&2
    return 1
  fi
}

# devlab_sectools_sha <amd64 value> <arm64 value>: the one for this VM's CPU; fails for any other.
devlab_sectools_sha() {
  case "$(dpkg --print-architecture)" in
  amd64) echo "$1" ;;
  arm64) echo "$2" ;;
  *)
    echo "devlab: Module 8's tools have no build for $(dpkg --print-architecture)" >&2
    return 1
    ;;
  esac
}

# devlab_trivy_install: /usr/local/bin/trivy at the pinned version.
devlab_trivy_install() {
  local sha arch dir rc=1
  [ "$(trivy --version 2>/dev/null | sed -n 's/^Version: //p')" = "$DEVLAB_TRIVY_VERSION" ] && return 0
  sha=$(devlab_sectools_sha "$DEVLAB_TRIVY_SHA256_amd64" "$DEVLAB_TRIVY_SHA256_arm64") || return 1
  arch=$(devlab_sectools_sha 64bit ARM64) || return 1
  dir=$(mktemp -d) || return 1
  if devlab_sectools_fetch \
    "https://github.com/aquasecurity/trivy/releases/download/v$DEVLAB_TRIVY_VERSION/trivy_${DEVLAB_TRIVY_VERSION}_Linux-$arch.tar.gz" \
    "$sha" "$dir/trivy.tar.gz" &&
    tar -C "$dir" --no-same-owner -xzf "$dir/trivy.tar.gz" trivy &&
    install -m 755 "$dir/trivy" /usr/local/bin/trivy; then
    rc=0
  fi
  rm -rf "$dir"
  return "$rc"
}

# devlab_gitleaks_install: /usr/local/bin/gitleaks at the pinned version.
devlab_gitleaks_install() {
  local sha arch dir rc=1
  [ "$(gitleaks version 2>/dev/null)" = "$DEVLAB_GITLEAKS_VERSION" ] && return 0
  sha=$(devlab_sectools_sha "$DEVLAB_GITLEAKS_SHA256_amd64" "$DEVLAB_GITLEAKS_SHA256_arm64") || return 1
  arch=$(devlab_sectools_sha x64 arm64) || return 1
  dir=$(mktemp -d) || return 1
  if devlab_sectools_fetch \
    "https://github.com/gitleaks/gitleaks/releases/download/v$DEVLAB_GITLEAKS_VERSION/gitleaks_${DEVLAB_GITLEAKS_VERSION}_linux_$arch.tar.gz" \
    "$sha" "$dir/gitleaks.tar.gz" &&
    tar -C "$dir" --no-same-owner -xzf "$dir/gitleaks.tar.gz" gitleaks &&
    install -m 755 "$dir/gitleaks" /usr/local/bin/gitleaks; then
    rc=0
  fi
  rm -rf "$dir"
  return "$rc"
}

# devlab_sops_install: /usr/local/bin/sops, the pinned file itself.
devlab_sops_install() {
  local sha arch dir rc=1
  sha=$(devlab_sectools_sha "$DEVLAB_SOPS_SHA256_amd64" "$DEVLAB_SOPS_SHA256_arm64") || return 1
  if echo "$sha  /usr/local/bin/sops" | sha256sum -c --quiet - >/dev/null 2>&1; then
    return 0
  fi
  arch=$(dpkg --print-architecture) || return 1
  dir=$(mktemp -d) || return 1
  if devlab_sectools_fetch \
    "https://github.com/getsops/sops/releases/download/v$DEVLAB_SOPS_VERSION/sops-v$DEVLAB_SOPS_VERSION.linux.$arch" \
    "$sha" "$dir/sops" &&
    install -m 755 "$dir/sops" /usr/local/bin/sops; then
    rc=0
  fi
  rm -rf "$dir"
  return "$rc"
}

# ---------------------------------------------------------------------------------------------
# Trivy's database

# devlab_registry_get <host> <repository> <manifests/…|blobs/…> <dest> [Accept]: a GET of the OCI
# distribution API, anonymous, with the pull token the registry asks for (if it asks for one).
devlab_registry_get() {
  local host=$1 repo=$2 path=$3 dest=$4 accept=${5:-*/*} challenge realm service token
  local -a auth=()
  challenge=$(curl -sS -o /dev/null -D - --proto '=https' --connect-timeout 20 -m 60 \
    "https://$host/v2/" | tr -d '\r' | sed -n 's/^[Ww][Ww][Ww]-[Aa]uthenticate: *Bearer //p')
  if [ -n "$challenge" ]; then
    realm=$(sed -n 's/.*realm="\([^"]*\)".*/\1/p' <<<"$challenge")
    service=$(sed -n 's/.*service="\([^"]*\)".*/\1/p' <<<"$challenge")
    token=$(curl -fsS --proto '=https' --connect-timeout 20 -m 60 -G "$realm" \
      --data-urlencode "service=$service" --data-urlencode "scope=repository:$repo:pull" |
      jq -r '.token // .access_token // empty') || return 1
    [ -n "$token" ] || return 1
    auth=(-H "Authorization: Bearer $token")
  fi
  # A blob answers with a redirect to a CDN; curl doesn't send the token there.
  curl -fsSL --proto '=https' --proto-redir '=https' --retry 3 --connect-timeout 20 \
    --speed-limit 1000 --speed-time 60 --max-time 900 -H "Accept: $accept" "${auth[@]}" \
    -o "$dest" "https://$host/v2/$repo/$path"
}

# devlab_trivy_db_fetch <dest>: the pinned db.tar.gz, from the first source whose manifest has its
# pinned digest and names the pinned layer, and whose layer has that SHA-256.
devlab_trivy_db_fetch() {
  local dest=$1 src host repo digest dir layer
  dir=$(mktemp -d) || return 1
  for src in "${DEVLAB_TRIVY_DB_SOURCES[@]}"; do
    host=${src%%/*} repo=${src#*/} digest=${src##*@}
    repo=${repo%@*}
    echo "Downloading Trivy's vulnerability database from $host..."
    if devlab_registry_get "$host" "$repo" "manifests/$digest" "$dir/manifest" \
      application/vnd.oci.image.manifest.v1+json &&
      [ "sha256:$(sha256sum <"$dir/manifest" | cut -d' ' -f1)" = "$digest" ] &&
      layer=$(jq -er --arg t "$DEVLAB_TRIVY_DB_MEDIATYPE" \
        '[.layers[] | select(.mediaType == $t)] | if length == 1 then .[0].digest else error end' \
        "$dir/manifest") &&
      [ "$layer" = "$DEVLAB_TRIVY_DB_SHA256" ] &&
      devlab_registry_get "$host" "$repo" "blobs/$layer" "$dest" &&
      [ "sha256:$(sha256sum <"$dest" | cut -d' ' -f1)" = "$layer" ]; then
      rm -rf "$dir"
      return 0
    fi
    echo "devlab: $host doesn't give the pinned database; trying the next source" >&2
    rm -f "$dest" "$dir/manifest"
  done
  rm -rf "$dir"
  echo "devlab: could not download Trivy's pinned vulnerability database" >&2
  return 1
}

# devlab_trivy_db_install: the pinned database in DEVLAB_TRIVY_CACHE/db, readable by everyone; nothing
# to do when it is there already.
devlab_trivy_db_install() {
  local db=$DEVLAB_TRIVY_CACHE/db stamp=$DEVLAB_TRIVY_CACHE/db.sha256 tmp rc=1
  if [ "$(cat "$stamp" 2>/dev/null)" = "$DEVLAB_TRIVY_DB_SHA256" ] && [ -s "$db/trivy.db" ] &&
    [ -s "$db/metadata.json" ]; then
    return 0
  fi
  install -d -m 755 "$DEVLAB_TRIVY_CACHE" || return 1
  tmp=$(mktemp -d "$DEVLAB_TRIVY_CACHE/.db.XXXXXX") || return 1
  if devlab_trivy_db_fetch "$tmp/db.tar.gz" &&
    tar -C "$tmp" --no-same-owner -xzf "$tmp/db.tar.gz" trivy.db metadata.json &&
    rm -f "$tmp/db.tar.gz" && chmod 755 "$tmp" && chmod 644 "$tmp/trivy.db" "$tmp/metadata.json"; then
    rm -rf "$db" "$stamp"
    mv "$tmp" "$db" && echo "$DEVLAB_TRIVY_DB_SHA256" >"$stamp" && rc=0
  fi
  rm -rf "$tmp"
  return "$rc"
}

# devlab_trivy_db_link <user>: <user>'s Trivy finds the pinned database where it looks by default
# (~/.cache/trivy/db), shared and read-only; its scan cache stays its own (~/.cache/trivy/fanal).
devlab_trivy_db_link() {
  local user=$1 home group
  home=$(getent passwd "$user" | cut -d: -f6) && [ -d "$home" ] || return 1
  group=$(id -gn "$user") || return 1
  install -d -o "$user" -g "$group" -m 755 "$home/.cache" "$home/.cache/trivy" || return 1
  rm -rf "${home:?}/.cache/trivy/db"
  ln -s "$DEVLAB_TRIVY_CACHE/db" "$home/.cache/trivy/db"
}

# devlab_sectools_quiet: Trivy sends usage data and asks for a new version, and `sops --version` asks
# GitHub for the latest release, unless told not to (project.md §1: no telemetry). For logins
# (/etc/environment) and the runner's jobs; the runner restarts when that changes.
DEVLAB_SECTOOLS_ENV=(TRIVY_DISABLE_TELEMETRY=true TRIVY_SKIP_VERSION_CHECK=true SOPS_DISABLE_VERSION_CHECK=true)
devlab_sectools_quiet() {
  local line dropin=/etc/systemd/system/gitea-runner.service.d/devlab-sectools.conf want
  for line in "${DEVLAB_SECTOOLS_ENV[@]}"; do
    grep -qxF "$line" /etc/environment || echo "$line" >>/etc/environment || return 1
  done
  [ -f /etc/systemd/system/gitea-runner.service ] || return 0
  want=$(printf '[Service]\nEnvironment=%s\n' "${DEVLAB_SECTOOLS_ENV[*]}")
  [ "$(cat "$dropin" 2>/dev/null)" = "$want" ] && return 0
  install -d -m 755 "${dropin%/*}" && printf '%s\n' "$want" >"$dropin" || return 1
  systemctl daemon-reload && systemctl try-restart gitea-runner
}

# devlab_trivy_scan <image> [trivy options...]: Trivy on a local Docker image with the pinned database,
# the way checks use it: offline, nothing written (scan cache in memory), no update, no version check,
# no telemetry, and only Docker's own copy of the image (never a registry).
devlab_trivy_scan() {
  local image=$1
  shift
  trivy image --cache-dir "$DEVLAB_TRIVY_CACHE" --cache-backend memory --skip-db-update \
    --skip-java-db-update --offline-scan --skip-version-check --disable-telemetry --image-src docker \
    --quiet "$@" "$image"
}

# devlab_trivy_fixable <image>: prints how many HIGH or CRITICAL findings with a fix the image has.
# Fails if the scan does.
devlab_trivy_fixable() {
  local out
  out=$(devlab_trivy_scan "$1" --scanners vuln --severity HIGH,CRITICAL --ignore-unfixed \
    --format json) || return 1
  jq '[.Results[]?.Vulnerabilities[]?] | length' <<<"$out"
}

# ---------------------------------------------------------------------------------------------
# ci and Module 2's VMs

# devlab_sectools_cache: for the cloud-init of lb, web1, web2 and db.
devlab_sectools_cache() {
  devlab_apt_cache "${DEVLAB_SECTOOLS_CACHE[@]}"
}

# devlab_sectools_install: everything `ci` needs for 8.5-8.7; downloads only what is missing.
devlab_sectools_install() {
  local user ref digest list
  devlab_apt_install --no-upgrade age || return 1
  devlab_trivy_install || return 1
  devlab_gitleaks_install || return 1
  devlab_sops_install || return 1
  devlab_trivy_db_install || return 1
  for user in root learner gitea-runner; do
    if id "$user" >/dev/null 2>&1; then
      devlab_trivy_db_link "$user" || return 1
    fi
  done
  devlab_sectools_quiet || return 1
  list=$(devlab_sectools_images) || return 1
  while read -r ref digest; do
    devlab_docker_pull "$ref" "$digest" || return 1
  done <<<"$list"
}

# devlab_sectools_images: "<tag> <digest>" of every image above, one per line.
devlab_sectools_images() {
  printf '%s\n' "${DEVLAB_SECTOOLS_IMAGES[@]}"
  devlab_docker_images "$DEVLAB_SECTOOLS_CLEAN"
}

# devlab_sectools_ready: true when everything of devlab_sectools_install is there (no network).
devlab_sectools_ready() {
  local sha ref digest list
  [ -x /usr/bin/age ] || return 1
  [ "$(trivy --version 2>/dev/null | sed -n 's/^Version: //p')" = "$DEVLAB_TRIVY_VERSION" ] || return 1
  [ "$(gitleaks version 2>/dev/null)" = "$DEVLAB_GITLEAKS_VERSION" ] || return 1
  sha=$(devlab_sectools_sha "$DEVLAB_SOPS_SHA256_amd64" "$DEVLAB_SOPS_SHA256_arm64") || return 1
  echo "$sha  /usr/local/bin/sops" | sha256sum -c --quiet - >/dev/null 2>&1 || return 1
  [ "$(cat "$DEVLAB_TRIVY_CACHE/db.sha256" 2>/dev/null)" = "$DEVLAB_TRIVY_DB_SHA256" ] || return 1
  list=$(devlab_sectools_images) || return 1
  while read -r ref digest; do
    [ "$(docker image inspect -f '{{.Id}}' "$ref" 2>/dev/null)" = "$digest" ] || return 1
  done <<<"$list"
}

# devlab_sectools_selftest: without any network (a namespace of its own), the first old image has
# HIGH/CRITICAL findings with a fix and today's Alpine of Module 3 (DEVLAB_SECTOOLS_CLEAN) none, on
# the pinned database. So a bump that breaks 8.5's premise fails the first boot, not the lab.
devlab_sectools_selftest() {
  local first=${DEVLAB_SECTOOLS_IMAGES[0]%% *} old clean
  # shellcheck disable=SC2016 # $1 of the inner bash
  local scan='source /opt/devlab/lib/sectools.sh && devlab_trivy_fixable "$1"'
  old=$(unshare -n bash -c "$scan" _ "$first") || return 1
  clean=$(unshare -n bash -c "$scan" _ "$DEVLAB_SECTOOLS_CLEAN") || return 1
  echo "devlab: offline scan, HIGH/CRITICAL with a fix: $first $old, $DEVLAB_SECTOOLS_CLEAN $clean"
  [ "$old" -gt 0 ] && [ "$clean" = 0 ]
}

# devlab_sectools_ci_provision: once, from ci's cloud-init (after devlab_ci_provision).
devlab_sectools_ci_provision() {
  devlab_sectools_install || return 1
  devlab_sectools_selftest || return 1
  echo "devlab: Module 8's tools ready (Trivy $DEVLAB_TRIVY_VERSION, database $DEVLAB_TRIVY_DB_BUILT," \
    "gitleaks $DEVLAB_GITLEAKS_VERSION, SOPS $DEVLAB_SOPS_VERSION, age)"
}

# devlab_sectools_ci: for 8.5-8.7's setups, after devlab_ci_reset (D65). A `ci` VM made by devlab 0.5
# or 0.6 has none of the tools in `clean`: they are downloaded now (about 0.3 GB), at every Start and
# Reset, until the VM is made again.
devlab_sectools_ci() {
  local user
  if devlab_sectools_ready; then
    # The learner may have removed their link; the runner's too.
    for user in root learner gitea-runner; do
      devlab_trivy_db_link "$user" || return 1
    done
    return 0
  fi
  echo "This ci VM was made by an older devlab: downloading the security tools (about 0.3 GB)..."
  devlab_sectools_install || return 1
  echo "This ci VM was made by an older devlab; delete it once (Settings → delete all devlab VMs)" \
    "to make Start fast."
}
