#!/usr/bin/env bash
# devlab security tools for `ci` (Module 8, labs 8.5-8.7; D60, D61, D65), installed at
# /opt/devlab/lib/sectools.sh in every VM: Trivy with a pinned vulnerability database, gitleaks and
# SOPS from their makers' GitHub releases (pinned by SHA-256), age from Ubuntu, and 8.5's base images
# (pinned by digest).
#
# vms/ci-cloud-init.yaml runs devlab_sectools_ci_provision, so all of it is part of `clean`. If that
# fails, the first boot still succeeds (Module 5 doesn't need these tools) and says so in its log.
# 8.5-8.7's setups call devlab_sectools_ci after devlab_ci_reset: it downloads whatever is missing (a
# `ci` VM made by an older devlab, or one whose first boot couldn't get them; about 0.3 GB at every
# Start and Reset until the VM is made again) and fails if it can't.
# (Module 2's VMs get nmap, fail2ban and wireguard-tools in their apt cache from their own cloud-init.)
#
# Every download happens inside the VM and is checked against its pin; devlab redistributes nothing.
# Every install step looks first at what is there, so a second run changes nothing. Every step returns
# on failure by itself, so the helpers are safe in `if` / `||` too.

# shellcheck source=/dev/null
source "$(dirname "${BASH_SOURCE[0]}")/docker.sh"

# Pinned versions (2026-12-17). Bump by PR, all together with the database below (D60, D61).
#
# Trivy 0.77.0 (2026-12-01), an immutable GitHub release. Trivy's own release process was attacked in
# March 2026 (GHSA-69fq-xp46-6x23). Checked by hand on 2026-12-17 against that advisory (last updated
# 2026-03-30): it names the binary v0.69.4 (GitHub, deb, rpm, get.trivy.dev, images on GHCR, ECR and
# Docker Hub), the Docker Hub images 0.69.5 and 0.69.6, trivy-action < 0.35.0 and setup-trivy < 0.2.6;
# 0.77.0 is none of them and came out eight months later. Trivy's later advisories (GHSA-q3fv-x8vg-qqm4,
# GHSA-mcj4-mphf-j9ff, GHSA-8rc5-4fr6-64pw) are fixed in 0.72.0 and older. The SHA-256 below equal the
# release's trivy_0.77.0_checksums.txt and GitHub's own digest of each file, and the checksum file's
# signature was checked (signed 2026-12-01 10:52 UTC) with
#   cosign verify-blob --certificate-oidc-issuer https://token.actions.githubusercontent.com \
#     --certificate-identity https://github.com/aquasecurity/trivy/.github/workflows/reusable-release.yaml@refs/tags/v0.77.0 \
#     --bundle trivy_0.77.0_checksums.txt.sigstore.json trivy_0.77.0_checksums.txt
# devlab never uses trivy-action, setup-trivy or the aquasec/trivy image (D60). A bump repeats all of
# these checks.
DEVLAB_TRIVY_VERSION=0.77.0
DEVLAB_TRIVY_SHA256_amd64=c9504e6ff8184b91e8e7266c84ad8538f76347f1e5488e07cb083855883cd9a6
DEVLAB_TRIVY_SHA256_arm64=fd74c0251b136a68532f1cdbe38c3a52c2da1b4f11b0b81f643babfbc36ca595
# gitleaks 8.30.1 (2026-03-21); no advisory. SHA-256 = gitleaks_8.30.1_checksums.txt = GitHub's digest
# (the release has no signature).
DEVLAB_GITLEAKS_VERSION=8.30.1
DEVLAB_GITLEAKS_SHA256_amd64=551f6fc83ea457d62a0d98237cbad105af8d557003051f41f3e7ca7b3f2470eb
DEVLAB_GITLEAKS_SHA256_arm64=e4a487ee7ccd7d3a7f7ec08657610aa3606637dab924210b3aee62570fb4b080
# SOPS 3.13.3 (2026-07-23): past every fixed SOPS advisory; GHSA-jgf3-f6rg-8x3h (a Vault token sent to
# the address an untrusted file names) is handled by SOPS_HC_VAULT_ALLOWLIST since 3.13.0, and nothing
# here has a Vault token. The file is the program itself; SHA-256 = sops-v3.13.3.checksums.txt =
# GitHub's digest, and the checksum file's signature was checked (signed 2026-07-23 05:08 UTC) with
#   cosign verify-blob --certificate-oidc-issuer https://token.actions.githubusercontent.com \
#     --certificate-identity https://github.com/getsops/sops/.github/workflows/release.yml@refs/tags/v3.13.3 \
#     --bundle sops-v3.13.3.checksums.sigstore.json sops-v3.13.3.checksums.txt
DEVLAB_SOPS_VERSION=3.13.3
DEVLAB_SOPS_SHA256_amd64=e5bec3346a873ae91d871550f3e698c1aad962aff462a080e40f25fde17fef6b
DEVLAB_SOPS_SHA256_arm64=53b0abacd38ef1b12a66d6c100956691b9cefce018d91f81e73ddf7438b94d77

# Trivy's vulnerability database (D61), schema 2. The workflow of aquasecurity/trivy-db pushes the same
# file, db.tar.gz (the layer below), to each registry with `oras push`, which writes the time into the
# manifest: so each registry has its own manifest digest for the same database. The layer's SHA-256 is
# the pin; each source's manifest digest names it. Sources in order: GitHub's registry, then Google's
# public mirror of Docker Hub's aquasec/trivy-db (Trivy's own first choice). A bump reads both manifest
# digests of one build (the tags `2` at the same time, or the workflow's log) and checks that they name
# the same layer. 155 MB to download, 2.0 GB unpacked (trivy.db). Measured 2026-12-17: builds of four
# weeks and two months before were still served by both sources.
# Only if every source says it doesn't have the pinned build any more (HTTP 404 or MANIFEST_UNKNOWN;
# plan risk 4), the newest build (tag `2`) is taken from the same sources, if it isn't older than the
# pinned one (no rollback to an old database), and marked "unpinned" with the day it was fetched:
# frozen in `clean` like the pinned one, but findings may differ from other computers'
# (devlab_trivy_db_state tells). Any other failure (no answer, too slow, 429, 5xx) takes nothing: the
# next devlab_sectools_ci tries the pinned build again.
DEVLAB_TRIVY_DB_BUILT="2026-12-17 13:38 UTC (manifests' created time; workflow run 50048395554)"
# The earliest of the pinned build's manifests' org.opencontainers.image.created (ghcr.io's).
DEVLAB_TRIVY_DB_CREATED=2026-12-17T13:38:17Z
DEVLAB_TRIVY_DB_SHA256=sha256:7692491aec87cf5df2b8e48a9b62384aad5b53bcb76f02d963f511802bb15925
DEVLAB_TRIVY_DB_SOURCES=(
  "ghcr.io/aquasecurity/trivy-db@sha256:862065ea682eb609960e8c4273d30a42c9ecceb898837c3708daff8b036cdada"
  "mirror.gcr.io/aquasec/trivy-db@sha256:23e3f1d996f3655f5bb42cdeb6046872cb06a50c1656053495a5386b5f5b283b"
)
DEVLAB_TRIVY_DB_TAG=2
DEVLAB_TRIVY_DB_MEDIATYPE=application/vnd.aquasec.trivy.db.layer.v1.tar+gzip
# A download that gets less than docker.sh's threshold (5 MiB in 60 s) gives up and goes on to the next
# source; no layer above 1 GiB is accepted, whatever a manifest says.
DEVLAB_TRIVY_DB_MIN_RATE=$((DEVLAB_DOCKER_MIN_BYTES / 60))
DEVLAB_TRIVY_DB_MAX_BYTES=$((1024 * 1024 * 1024))
# Unpacked, trivy.db may grow to 8 GiB (2.0 GB in 2026-12); more is refused, not written to the disk.
DEVLAB_TRIVY_DB_MAX_UNPACKED=$((8 * 1024 * 1024 * 1024))
# A Trivy cache folder that holds only the database (db/trivy.db, db/metadata.json), read by everyone,
# and the stamp that says which database it is. Checks use it directly (devlab_trivy_scan); root,
# learner and the runner find it at ~/.cache/trivy/db.
DEVLAB_TRIVY_CACHE=/var/cache/devlab/trivy
DEVLAB_TRIVY_STAMP=$DEVLAB_TRIVY_CACHE/db.sha256
export DEVLAB_TRIVY_CACHE

# For logins (/etc/environment) and the runner's jobs: no usage data and no version checks (project.md
# §1: no telemetry); a plain `trivy image` never replaces the pinned database; and no Java database:
# Trivy would download 1.5 GB of it at the first jar it meets, so scans of images with Java programs
# stop with Trivy's own message instead. Module 8's scan labs use images without Java (D61).
DEVLAB_SECTOOLS_ENV=(TRIVY_DISABLE_TELEMETRY=true TRIVY_SKIP_VERSION_CHECK=true TRIVY_SKIP_DB_UPDATE=true
  TRIVY_SKIP_JAVA_DB_UPDATE=true SOPS_DISABLE_VERSION_CHECK=true)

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
# again. 8.5's check needs the package zlib in its list (it writes an old version there): look at that
# when you change this image.
DEVLAB_SECTOOLS_CLEAN=alpine:3.25

# ---------------------------------------------------------------------------------------------
# Tools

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

# devlab_sectools_by_arch <amd64 value> <arm64 value>: the one for this VM's CPU; fails for any other.
devlab_sectools_by_arch() {
  case "$(dpkg --print-architecture)" in
  amd64) echo "$1" ;;
  arm64) echo "$2" ;;
  *)
    echo "devlab: the tools of the labs have no build for $(dpkg --print-architecture)" >&2
    return 1
    ;;
  esac
}

# devlab_sectools_get <url> <sha256> <file in the download> <name in /usr/local/bin>: the program,
# from a .tar.gz, or the download itself when <file in the download> is "-". In a subshell with its own
# traps, so an interrupted download leaves no temporary folder behind.
devlab_sectools_get() {
  (
    url=$1 sha=$2 member=$3 name=$4
    dir=$(mktemp -d) || exit 1
    trap 'rm -rf "$dir"' EXIT
    trap 'exit 1' INT TERM HUP
    devlab_sectools_fetch "$url" "$sha" "$dir/download" || exit 1
    if [ "$member" = - ]; then
      install -m 755 "$dir/download" "/usr/local/bin/$name"
    else
      tar -C "$dir" --no-same-owner -xzf "$dir/download" "$member" &&
        install -m 755 "$dir/$member" "/usr/local/bin/$name"
    fi
  )
}

# devlab_trivy_install: /usr/local/bin/trivy at the pinned version.
devlab_trivy_install() {
  local sha arch
  [ "$(trivy --version 2>/dev/null | sed -n 's/^Version: //p')" = "$DEVLAB_TRIVY_VERSION" ] && return 0
  sha=$(devlab_sectools_by_arch "$DEVLAB_TRIVY_SHA256_amd64" "$DEVLAB_TRIVY_SHA256_arm64") || return 1
  arch=$(devlab_sectools_by_arch 64bit ARM64) || return 1
  devlab_sectools_get \
    "https://github.com/aquasecurity/trivy/releases/download/v$DEVLAB_TRIVY_VERSION/trivy_${DEVLAB_TRIVY_VERSION}_Linux-$arch.tar.gz" \
    "$sha" trivy trivy
}

# devlab_gitleaks_install: /usr/local/bin/gitleaks at the pinned version.
devlab_gitleaks_install() {
  local sha arch
  [ "$(gitleaks version 2>/dev/null)" = "$DEVLAB_GITLEAKS_VERSION" ] && return 0
  sha=$(devlab_sectools_by_arch "$DEVLAB_GITLEAKS_SHA256_amd64" "$DEVLAB_GITLEAKS_SHA256_arm64") || return 1
  arch=$(devlab_sectools_by_arch x64 arm64) || return 1
  devlab_sectools_get \
    "https://github.com/gitleaks/gitleaks/releases/download/v$DEVLAB_GITLEAKS_VERSION/gitleaks_${DEVLAB_GITLEAKS_VERSION}_linux_$arch.tar.gz" \
    "$sha" gitleaks gitleaks
}

# devlab_sops_ok: /usr/local/bin/sops is the pinned file.
devlab_sops_ok() {
  local sha
  sha=$(devlab_sectools_by_arch "$DEVLAB_SOPS_SHA256_amd64" "$DEVLAB_SOPS_SHA256_arm64") || return 1
  echo "$sha  /usr/local/bin/sops" | sha256sum -c --quiet - >/dev/null 2>&1
}

# devlab_sops_install: /usr/local/bin/sops, the pinned file itself.
devlab_sops_install() {
  local sha arch
  devlab_sops_ok && return 0
  sha=$(devlab_sectools_by_arch "$DEVLAB_SOPS_SHA256_amd64" "$DEVLAB_SOPS_SHA256_arm64") || return 1
  arch=$(dpkg --print-architecture) || return 1
  devlab_sectools_get \
    "https://github.com/getsops/sops/releases/download/v$DEVLAB_SOPS_VERSION/sops-v$DEVLAB_SOPS_VERSION.linux.$arch" \
    "$sha" - sops
}

# ---------------------------------------------------------------------------------------------
# Trivy's database

# devlab_registry_get <host> <repository> <manifests/…|blobs/…> <dest> <max bytes> [Accept]: a GET of
# the OCI distribution API, anonymous, with the pull token the registry asks for (if it asks for one).
# Returns 0 with the answer in <dest>; 2 if the registry says it doesn't have it (HTTP 404, or an error
# MANIFEST_UNKNOWN); 1 for anything else. A registry that doesn't answer is left after 20 s; a download
# that crawls (DEVLAB_TRIVY_DB_MIN_RATE), and a 429 or 5xx, are tried again within two minutes, then
# given up, so the next source gets its turn.
devlab_registry_get() {
  local host=$1 repo=$2 path=$3 dest=$4 max=$5 accept=${6:-*/*} challenge realm service token out rc code
  local -a auth=()
  challenge=$(curl -sS -o /dev/null -D - --proto '=https' --connect-timeout 20 -m 60 \
    "https://$host/v2/") || return 1
  challenge=$(tr -d '\r' <<<"$challenge" | sed -n 's/^[Ww][Ww][Ww]-[Aa]uthenticate: *Bearer //p')
  if [ -n "$challenge" ]; then
    realm=$(sed -n 's/.*realm="\([^"]*\)".*/\1/p' <<<"$challenge")
    service=$(sed -n 's/.*service="\([^"]*\)".*/\1/p' <<<"$challenge")
    token=$(curl -fsS --proto '=https' --connect-timeout 20 -m 60 --max-filesize 65536 -G "$realm" \
      --data-urlencode "service=$service" --data-urlencode "scope=repository:$repo:pull" |
      jq -r '.token // .access_token // empty') || return 1
    [ -n "$token" ] || return 1
    auth=(-H "Authorization: Bearer $token")
  fi
  # A blob answers with a redirect to a CDN; curl doesn't send the token there. No -f: the status and
  # the error's body tell "not there" from "not now". `|| rc=$?` keeps a failure from ending a caller
  # that runs under set -e.
  rc=0
  out=$(curl -sSL --proto '=https' --proto-redir '=https' --connect-timeout 20 --retry 2 \
    --retry-max-time 120 --speed-limit "$DEVLAB_TRIVY_DB_MIN_RATE" --speed-time 60 --max-time 1800 \
    --max-filesize "$max" -w '%{http_code}' -H "Accept: $accept" "${auth[@]}" -o "$dest" \
    "https://$host/v2/$repo/$path") || rc=$?
  code=${out: -3}
  [ "$rc" = 0 ] && [ "$code" = 200 ] && return 0
  if [ "$rc" = 0 ] && { [ "$code" = 404 ] || { [[ $code == 4?? ]] &&
    jq -e 'any(.errors[]?; .code == "MANIFEST_UNKNOWN")' "$dest" >/dev/null 2>&1; }; }; then
    rm -f "$dest"
    echo "devlab: $host doesn't have ${path%%/*} ${path#*/} (HTTP $code)" >&2
    return 2
  fi
  rm -f "$dest"
  echo "devlab: $host: download failed (HTTP ${code:-none}, curl exit $rc)" >&2
  return 1
}

# devlab_trivy_db_newer <manifest>: the manifest says it was made no earlier than the pinned build. One
# without a valid date is refused (Trivy's maker's workflow always writes it), so a stale or rolled-back
# tag never replaces the pin.
devlab_trivy_db_newer() {
  local created
  created=$(jq -r '.annotations["org.opencontainers.image.created"] // empty' "$1")
  if [[ $created =~ ^[0-9]{4}-[0-9]{2}-[0-9]{2}T[0-9]{2}:[0-9]{2}:[0-9]{2}(\.[0-9]+)?Z$ ]] &&
    [ "$(date -u -d "$created" +%s)" -ge "$(date -u -d "$DEVLAB_TRIVY_DB_CREATED" +%s)" ]; then
    return 0
  fi
  echo "devlab: refusing a database made ${created:-at an unknown time}: not a valid time at or after" \
    "the pinned build ($DEVLAB_TRIVY_DB_CREATED)" >&2
  return 1
}

# devlab_trivy_db_get <host> <repository> <digest or tag> <dest> [layer]: the database layer of that
# manifest, after checking that the manifest has the digest it was asked for by (when asked by digest)
# or isn't older than the pin (when asked by tag), exactly one layer of the database's media type, of a
# sane size, and, if given, that layer; then the download's SHA-256 against the layer's digest. Prints
# the layer's digest. Returns 2 if the registry doesn't have the manifest, 1 for any other failure.
devlab_trivy_db_get() {
  local host=$1 repo=$2 ref=$3 dest=$4 want=${5:-} manifest layer size rc
  manifest=$(mktemp) || return 1
  rc=0
  devlab_registry_get "$host" "$repo" "manifests/$ref" "$manifest" 65536 \
    application/vnd.oci.image.manifest.v1+json || rc=$?
  if [ "$rc" = 0 ] &&
    if [[ $ref == sha256:* ]]; then
      [ "sha256:$(sha256sum <"$manifest" | cut -d' ' -f1)" = "$ref" ]
    else
      devlab_trivy_db_newer "$manifest"
    fi &&
    read -r layer size < <(jq -er --arg t "$DEVLAB_TRIVY_DB_MEDIATYPE" \
      '[.layers[] | select(.mediaType == $t)] | if length == 1 and (.[0].digest | test("^sha256:[0-9a-f]{64}$"))
       and (.[0].size | type == "number") then "\(.[0].digest) \(.[0].size)" else error end' "$manifest") &&
    [ "$size" -gt 0 ] && [ "$size" -le "$DEVLAB_TRIVY_DB_MAX_BYTES" ] &&
    { [ -z "$want" ] || [ "$layer" = "$want" ]; } &&
    devlab_registry_get "$host" "$repo" "blobs/$layer" "$dest" "$size" &&
    [ "sha256:$(sha256sum <"$dest" | cut -d' ' -f1)" = "$layer" ]; then
    rm -f "$manifest"
    echo "$layer"
    return 0
  fi
  rm -f "$manifest" "$dest"
  [ "$rc" = 2 ] && return 2
  return 1
}

# devlab_trivy_db_fetch <dest>: db.tar.gz into <dest>, and prints its stamp: the pinned layer from the
# first source that has it. Only if every source says it doesn't have the pinned build (plan risk 4):
# the newest build from the first source that has one, stamped "unpinned <day> <layer> <the pin it
# stands in for>".
devlab_trivy_db_fetch() {
  local dest=$1 src host repo digest layer rc gone=yes
  for src in "${DEVLAB_TRIVY_DB_SOURCES[@]}"; do
    host=${src%%/*} repo=${src#*/} digest=${src##*@}
    repo=${repo%@*}
    echo "Downloading Trivy's vulnerability database from $host..." >&2
    rc=0
    devlab_trivy_db_get "$host" "$repo" "$digest" "$dest" "$DEVLAB_TRIVY_DB_SHA256" >/dev/null || rc=$?
    if [ "$rc" = 0 ]; then
      echo "$DEVLAB_TRIVY_DB_SHA256"
      return 0
    fi
    [ "$rc" = 2 ] || gone=no
    echo "devlab: $host doesn't give the pinned database; trying the next source" >&2
  done
  if [ "$gone" = no ]; then
    echo "devlab: could not download Trivy's pinned database now (a source didn't answer, was too" \
      "slow or refused); it is tried again at the Start of labs 8.5-8.7" >&2
    return 1
  fi
  echo "devlab: WARNING: no source has Trivy's pinned database ($DEVLAB_TRIVY_DB_BUILT) any more." \
    "Taking today's database instead: scans here may differ from other computers' and from the" \
    "lessons. Please report this, so devlab can pin a newer one." >&2
  for src in "${DEVLAB_TRIVY_DB_SOURCES[@]}"; do
    host=${src%%/*} repo=${src#*/}
    repo=${repo%@*}
    echo "Downloading Trivy's newest vulnerability database from $host (unpinned)..." >&2
    if layer=$(devlab_trivy_db_get "$host" "$repo" "$DEVLAB_TRIVY_DB_TAG" "$dest"); then
      echo "unpinned $(date -u +%F) $layer $DEVLAB_TRIVY_DB_SHA256"
      return 0
    fi
  done
  echo "devlab: could not download Trivy's vulnerability database" >&2
  return 1
}

# devlab_trivy_db_state: "pinned", "unpinned <day>" (plan risk 4: the newest database of that day,
# because the pinned one was gone) or "missing" (also an incomplete one, or one of an older pin).
devlab_trivy_db_state() {
  local stamp
  if [ ! -s "$DEVLAB_TRIVY_CACHE/db/trivy.db" ] || [ ! -s "$DEVLAB_TRIVY_CACHE/db/metadata.json" ]; then
    echo missing
    return
  fi
  stamp=$(cat "$DEVLAB_TRIVY_STAMP" 2>/dev/null)
  if [ "$stamp" = "$DEVLAB_TRIVY_DB_SHA256" ]; then
    echo pinned
  elif [[ $stamp =~ ^unpinned\ ([0-9]{4}-[0-9]{2}-[0-9]{2})\ sha256:[0-9a-f]{64}\ (sha256:[0-9a-f]{64})$ ]] &&
    [ "${BASH_REMATCH[2]}" = "$DEVLAB_TRIVY_DB_SHA256" ]; then
    echo "unpinned ${BASH_REMATCH[1]}"
  else
    echo missing
  fi
}

# devlab_trivy_db_untar <archive> <member> <dest> <max bytes>: the contents of one file of a .tar.gz
# into <dest>, refused (and not written further) above <max bytes>.
devlab_trivy_db_untar() {
  (
    set -o pipefail
    tar -xzOf "$1" "$2" | head -c "$(($4 + 1))" >"$3"
  ) && [ "$(stat -c %s "$3")" -le "$4" ]
}

# devlab_trivy_db_install: the database in DEVLAB_TRIVY_CACHE/db, readable by everyone; nothing to do
# when it is there already (also an unpinned one: it stays frozen, see above). From the archive only
# trivy.db and metadata.json, each once and as a regular file (no link, no folder), with a size cap.
# In a subshell with its own traps, and leftovers of an interrupted run are swept first.
devlab_trivy_db_install() {
  [ "$(devlab_trivy_db_state)" = missing ] || return 0
  install -d -m 755 "$DEVLAB_TRIVY_CACHE" || return 1
  rm -rf "$DEVLAB_TRIVY_CACHE"/.db.*
  (
    set -o pipefail
    tmp=$(mktemp -d "$DEVLAB_TRIVY_CACHE/.db.XXXXXX") || exit 1
    trap 'rm -rf "$tmp"' EXIT
    trap 'exit 1' INT TERM HUP
    stamp=$(devlab_trivy_db_fetch "$tmp/db.tar.gz") || exit 1
    types=$(tar -tvzf "$tmp/db.tar.gz" trivy.db metadata.json | cut -c1 | tr -d '\n')
    if [ "$types" != -- ] ||
      ! devlab_trivy_db_untar "$tmp/db.tar.gz" trivy.db "$tmp/trivy.db" "$DEVLAB_TRIVY_DB_MAX_UNPACKED" ||
      ! devlab_trivy_db_untar "$tmp/db.tar.gz" metadata.json "$tmp/metadata.json" 65536; then
      echo "devlab: Trivy's database archive is not as expected (two regular files of sane size);" \
        "refusing it" >&2
      exit 1
    fi
    rm -f "$tmp/db.tar.gz"
    # Trivy warns about a database whose download time it doesn't know.
    jq -e --arg t "$(date -u +%FT%TZ)" '.DownloadedAt = $t' "$tmp/metadata.json" >"$tmp/m" &&
      mv "$tmp/m" "$tmp/metadata.json" || exit 1
    chmod 755 "$tmp" && chmod 644 "$tmp/trivy.db" "$tmp/metadata.json" || exit 1
    rm -rf "$DEVLAB_TRIVY_CACHE/db" "$DEVLAB_TRIVY_STAMP"
    mv "$tmp" "$DEVLAB_TRIVY_CACHE/db" && echo "$stamp" >"$DEVLAB_TRIVY_STAMP"
  )
}

# devlab_trivy_db_link <user>: <user>'s Trivy finds the shared database where it looks by default
# (~/.cache/trivy/db); its scan cache stays its own (~/.cache/trivy/fanal). Done as <user>, so a link
# that <user> put in place of ~/.cache or ~/.cache/trivy is replaced, never followed with root's
# rights. Nothing to do for a user that doesn't exist.
devlab_trivy_db_link() {
  local user=$1 home
  id "$user" >/dev/null 2>&1 || return 0
  home=$(getent passwd "$user" | cut -d: -f6) && [ -d "$home" ] || return 1
  # shellcheck disable=SC2016 # $1 and $2 of the inner sh
  (cd / && runuser -u "$user" -- sh -ec '
    c=$1/.cache
    if [ -L "$c" ]; then rm -f "$c"; fi
    mkdir -p "$c"
    if [ -L "$c/trivy" ]; then rm -f "$c/trivy"; fi
    mkdir -p "$c/trivy"
    if [ ! -L "$c/trivy/db" ]; then rm -rf "$c/trivy/db"; fi
    ln -sfn "$2" "$c/trivy/db"
  ' _ "$home" "$DEVLAB_TRIVY_CACHE/db")
}

# devlab_sectools_quiet: DEVLAB_SECTOOLS_ENV for logins (/etc/environment) and the runner's jobs (a
# drop-in; the runner restarts when it changes).
devlab_sectools_quiet() {
  local line dropin=/etc/systemd/system/gitea-runner.service.d/devlab-sectools.conf want
  for line in "${DEVLAB_SECTOOLS_ENV[@]}"; do
    if ! grep -qxF "$line" /etc/environment 2>/dev/null; then
      # A last line without its newline would be joined with ours.
      if [ -s /etc/environment ] && [ -n "$(tail -c 1 /etc/environment)" ]; then
        echo >>/etc/environment || return 1
      fi
      echo "$line" >>/etc/environment || return 1
    fi
  done
  [ -f /etc/systemd/system/gitea-runner.service ] || return 0
  want=$(printf '[Service]\nEnvironment=%s\n' "${DEVLAB_SECTOOLS_ENV[*]}")
  [ "$(cat "$dropin" 2>/dev/null)" = "$want" ] && return 0
  install -d -m 755 "${dropin%/*}" && printf '%s\n' "$want" >"$dropin" || return 1
  systemctl daemon-reload && systemctl try-restart gitea-runner
}

# devlab_trivy_scan <image> [trivy options...]: Trivy on a local Docker image with the shared database,
# the way checks use it: offline, nothing written (scan cache in memory), no update, no version check,
# no telemetry, and only Docker's own copy of the image (never a registry). There is no Java database:
# an image with a jar fails the scan (D61).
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
# ci

# devlab_sectools_install: everything `ci` needs for 8.5-8.7; downloads only what is missing.
devlab_sectools_install() {
  local user ref digest list
  # First, so that whatever comes of the rest, Trivy and SOPS never run here without these settings.
  devlab_sectools_quiet || return 1
  devlab_apt_install --no-upgrade age || return 1
  devlab_trivy_install || return 1
  devlab_gitleaks_install || return 1
  devlab_sops_install || return 1
  devlab_trivy_db_install || return 1
  for user in root learner gitea-runner; do
    devlab_trivy_db_link "$user" || return 1
  done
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

# devlab_sectools_ready: true when everything of devlab_sectools_install is there (no network). An
# unpinned database counts: it stays as it is.
devlab_sectools_ready() {
  local ref digest list
  [ -x /usr/bin/age ] || return 1
  [ "$(trivy --version 2>/dev/null | sed -n 's/^Version: //p')" = "$DEVLAB_TRIVY_VERSION" ] || return 1
  [ "$(gitleaks version 2>/dev/null)" = "$DEVLAB_GITLEAKS_VERSION" ] || return 1
  devlab_sops_ok || return 1
  [ "$(devlab_trivy_db_state)" != missing ] || return 1
  list=$(devlab_sectools_images) || return 1
  while read -r ref digest; do
    [ "$(docker image inspect -f '{{.Id}}' "$ref" 2>/dev/null)" = "$digest" ] || return 1
  done <<<"$list"
}

# devlab_sectools_selftest: without any network (a namespace of its own), the first old image has
# HIGH/CRITICAL findings with a fix, and on the pinned database today's Alpine of Module 3
# (DEVLAB_SECTOOLS_CLEAN) has none. It runs in ci's first boot and at every Start of 8.5-8.7, so a
# bump that breaks 8.5's premise fails there (and in the nightly run), not in a learner's check. On an
# unpinned database the clean image's number is only shown: a new CVE may have come since.
devlab_sectools_selftest() {
  local first=${DEVLAB_SECTOOLS_IMAGES[0]%% *} old clean state
  # shellcheck disable=SC2016 # $1 of the inner bash
  local scan='source /opt/devlab/lib/sectools.sh && devlab_trivy_fixable "$1"'
  state=$(devlab_trivy_db_state)
  old=$(unshare -n bash -c "$scan" _ "$first") || return 1
  clean=$(unshare -n bash -c "$scan" _ "$DEVLAB_SECTOOLS_CLEAN") || return 1
  echo "devlab: offline scan ($state database), HIGH/CRITICAL with a fix: $first $old," \
    "$DEVLAB_SECTOOLS_CLEAN $clean"
  [ "$old" -gt 0 ] || return 1
  [ "$state" != pinned ] || [ "$clean" = 0 ]
}

# devlab_sectools_ci_provision: once, from ci's cloud-init (after devlab_ci_provision). Never fails the
# first boot: Module 5 doesn't need these tools, and 8.5-8.7's setups (devlab_sectools_ci) download
# what is missing.
devlab_sectools_ci_provision() {
  if devlab_sectools_install && devlab_sectools_selftest; then
    echo "devlab: Module 8's tools ready (Trivy $DEVLAB_TRIVY_VERSION, database:" \
      "$(devlab_trivy_db_state), gitleaks $DEVLAB_GITLEAKS_VERSION, SOPS $DEVLAB_SOPS_VERSION, age)"
    return 0
  fi
  echo "devlab: WARNING: Module 8's tools (Trivy, its database, gitleaks, SOPS, age, 8.5's images)" \
    "are not complete on this VM. Module 5 doesn't need them; labs 8.5-8.7 download what is missing" \
    "at their Start (about 0.3 GB each time)." >&2
  return 0
}

# devlab_sectools_ci: for 8.5-8.7's setups. Call it after devlab_ci_reset, every time: that reset puts
# the runner's home back as it was before these tools, so its link to the database is gone. Downloads
# what is missing (D65) and fails if it can't, or if the self-test fails.
devlab_sectools_ci() {
  local user state
  if ! devlab_sectools_ready; then
    echo "This $(hostname) VM doesn't have all of Module 8's tools yet: downloading them (about 0.3 GB)..."
    devlab_sectools_install || return 1
    echo "To make Start fast again, delete this $(hostname) VM once (Settings → delete all devlab VMs); devlab" \
      "makes it again with the tools in it."
  fi
  for user in root learner gitea-runner; do
    devlab_trivy_db_link "$user" || return 1
  done
  devlab_sectools_quiet || return 1
  state=$(devlab_trivy_db_state)
  if [ "$state" != pinned ]; then
    echo "Note: Trivy's database on this VM is the newest one of ${state#unpinned }, not devlab's pinned" \
      "one, which was gone when the VM was made: findings may differ from the lessons."
  fi
  if ! devlab_sectools_selftest; then
    echo "devlab's own test of Trivy failed on this VM (the scans of the lab would be wrong); please" \
      "report it." >&2
    return 1
  fi
}
