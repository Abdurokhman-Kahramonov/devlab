#!/usr/bin/env bash
# devlab helpers for OpenTofu (decisions D70, D71, D84), installed at /opt/devlab/lib/tofu.sh in every VM:
# the program and the providers a VM needs (hashicorp/kubernetes on `cap`, aws and google on `cloud`) in
# OpenTofu's own builds, all from GitHub releases and pinned by SHA-256. The providers lie in a folder of
# this VM, and /etc/tofu.rc allows only that folder, so `tofu init` never asks a provider registry (a
# registry *module* in the code still makes it ask the internet: the labs use none).
# vms/cap-cloud-init.yaml installs it (capstone.sh); a setup calls devlab_tofu_install again, which does
# nothing when all is there. Every step returns on failure by itself, so the helpers are safe in `if` / `||`.

# For devlab_sectools_get, _fetch and _by_arch: a pinned download.
# shellcheck source=/dev/null
source "$(dirname "${BASH_SOURCE[0]}")/sectools.sh"

# Pinned versions (2026-12-23). Bump by PR, and repeat these checks. The SHA-256 equal the releases' own
# SHA256SUMS files and GitHub's digest of each file. OpenTofu's checksum file is signed (2026-12-22 15:02
# UTC), checked with cosign 3.1.7 inside a lab VM ("Verified OK"; another branch as identity is refused):
#   cosign verify-blob --certificate-oidc-issuer https://token.actions.githubusercontent.com \
#     --certificate-identity https://github.com/opentofu/opentofu/.github/workflows/release.yml@refs/heads/v1.13 \
#     --signature tofu_1.13.13_SHA256SUMS.sig --certificate tofu_1.13.13_SHA256SUMS.pem tofu_1.13.13_SHA256SUMS
# The checksum files of the providers' releases are signed with OpenTofu's provider key. That is the check that
# counts: SHA256SUMS and GitHub's digest come from the same page. All three below were verified on 2026-12-27
# ("Good signature"; a changed file is refused). The key is E3E6 E43D 84CB 852E ADB0 051D 0C0A F313 E5FD 9F80, from
# registry.opentofu.org/v1/providers/hashicorp/<provider>/<version>/download/linux/amd64 (signing_keys):
#   gpg --verify terraform-provider-<provider>_<version>_SHA256SUMS.sig terraform-provider-<provider>_<version>_SHA256SUMS
DEVLAB_TOFU_VERSION=1.13.13
DEVLAB_TOFU_SHA256_amd64=a3abfbe70027d0fe860b3c47d8fb4cdc7c306a74cc7ffaf1761cd7a99234088f
DEVLAB_TOFU_SHA256_arm64=379df860e3b0961bb78d25762a6ef2b670a461cf40df4da9684221b4d9625a8e
DEVLAB_TOFU_KUBERNETES_VERSION=3.6.0
DEVLAB_TOFU_KUBERNETES_SHA256_amd64=b4166b0d00a41cd86e84ef6ef9c9979b401f7d0cdf328f846d28b285dd1d0b45
DEVLAB_TOFU_KUBERNETES_SHA256_arm64=8f99dde953cd2f08af356bb0864cf4f21eae5b25a0d9e9f606e12432a3ec246d

# The providers of Module 6 (2026-12-27). Their zips aren't kept (see "unpacked" below), so the unpacked folder
# has a pin of its own, for each CPU type: devlab_tofu_folder_sha of the checked zip's files. It is the same
# number as OpenTofu's checksum in a lock file (h1), which has it in base64: xxd -r -p <<<"$sha" | base64
DEVLAB_TOFU_AWS_VERSION=6.75.0
DEVLAB_TOFU_AWS_SHA256_amd64=165a8e11567121976a305d34aad552e5ee0a1f971b74f005e0afd0492b0062be
DEVLAB_TOFU_AWS_SHA256_arm64=3bbc7c2777b9cd86aa56a8c5c7fe6c2eb5db3fcfdca3b4b4325e369ba59e0062
DEVLAB_TOFU_AWS_FOLDER_SHA256_amd64=6332e4bd65708338a7ccfd493506ed5f9defaf00303e5135b1b91aa810cd24b2
DEVLAB_TOFU_AWS_FOLDER_SHA256_arm64=e33f59499ce3f7c065e79c4dfb0068f3a760e37cfe7c4c4c6d7c368b17bb1395
DEVLAB_TOFU_GOOGLE_VERSION=8.12.0
DEVLAB_TOFU_GOOGLE_SHA256_amd64=3d9eee56fd44148a429baee37fb6f631f5cba86b1c2f3072da9bcc2d75f7eb5c
DEVLAB_TOFU_GOOGLE_SHA256_arm64=c56ee8ff838446f2fea6de4676e219919c1771fef64d8b70f0b1486cfb0c4e7d
DEVLAB_TOFU_GOOGLE_FOLDER_SHA256_amd64=f0baaeed5e1dbb7978de3cea0ea2db404af7e1eec2e076aade723ece791e1ed6
DEVLAB_TOFU_GOOGLE_FOLDER_SHA256_arm64=5fb2ea11575659187fbac611a833efd593f12484f8fad802ee2eac00a6aafbbc

# The providers this VM gets, separated by spaces: kubernetes, aws, google. A library that needs others
# sets this before it sources this file.
DEVLAB_TOFU_PROVIDERS=${DEVLAB_TOFU_PROVIDERS:-kubernetes}

# OpenTofu knows two forms of a provider in such a folder, and each provider here has one of them:
#   packed    <mirror>/<registry>/<maker>/<provider>/<the release's zip file>
#   unpacked  <mirror>/<registry>/<maker>/<provider>/<version>/linux_<cpu>/<the files of the zip>
# `tofu init` unpacks a zip into every folder it runs in, but only links to an unpacked one. For aws that
# is 3.3 s and 778 MB per folder against 0.5 s and 28 KB (measured on 2026-12-27).
DEVLAB_TOFU_MIRROR=/usr/local/share/devlab/tofu-providers
DEVLAB_TOFU_MAKER_DIR=$DEVLAB_TOFU_MIRROR/registry.opentofu.org/hashicorp
# Outside the mirror, so that OpenTofu never sees a half unpacked provider; on the same disk.
DEVLAB_TOFU_UNPACK_DIR=/usr/local/share/devlab/tofu-unpack
DEVLAB_TOFU_RC=/etc/tofu.rc
export TF_CLI_CONFIG_FILE=$DEVLAB_TOFU_RC

# devlab_tofu_pins <provider>: "<version> <form> <SHA-256 of the zip> <the folder's, or ->" for this
# VM's CPU; fails for a provider without pins.
devlab_tofu_pins() {
  local zip folder=-
  case $1 in
  kubernetes)
    zip=$(devlab_sectools_by_arch "$DEVLAB_TOFU_KUBERNETES_SHA256_amd64" \
      "$DEVLAB_TOFU_KUBERNETES_SHA256_arm64") || return 1
    echo "$DEVLAB_TOFU_KUBERNETES_VERSION packed $zip $folder"
    ;;
  aws)
    zip=$(devlab_sectools_by_arch "$DEVLAB_TOFU_AWS_SHA256_amd64" "$DEVLAB_TOFU_AWS_SHA256_arm64") || return 1
    folder=$(devlab_sectools_by_arch "$DEVLAB_TOFU_AWS_FOLDER_SHA256_amd64" \
      "$DEVLAB_TOFU_AWS_FOLDER_SHA256_arm64") || return 1
    echo "$DEVLAB_TOFU_AWS_VERSION unpacked $zip $folder"
    ;;
  google)
    zip=$(devlab_sectools_by_arch "$DEVLAB_TOFU_GOOGLE_SHA256_amd64" \
      "$DEVLAB_TOFU_GOOGLE_SHA256_arm64") || return 1
    folder=$(devlab_sectools_by_arch "$DEVLAB_TOFU_GOOGLE_FOLDER_SHA256_amd64" \
      "$DEVLAB_TOFU_GOOGLE_FOLDER_SHA256_arm64") || return 1
    echo "$DEVLAB_TOFU_GOOGLE_VERSION unpacked $zip $folder"
    ;;
  *)
    echo "devlab: no pinned OpenTofu provider named $1" >&2
    return 1
    ;;
  esac
}

# devlab_tofu_folder_sha <folder>: one SHA-256 for the names and the contents of all its files; fails when
# there is anything but files in it.
devlab_tofu_folder_sha() {
  (
    cd "$1" 2>/dev/null && [ -z "$(find . -mindepth 1 ! -type f)" ] || exit 1
    set -o pipefail
    find . -type f -printf '%P\0' | LC_ALL=C sort -z | xargs -0 sha256sum | sha256sum | cut -d ' ' -f 1
  )
}

# devlab_tofu_provider_file <provider>: where it lies, for this VM's CPU: its zip, or the program in the
# folder of an unpacked provider.
devlab_tofu_provider_file() {
  local arch pins version form
  arch=$(devlab_sectools_by_arch amd64 arm64) || return 1
  pins=$(devlab_tofu_pins "$1") || return 1
  read -r version form _ <<<"$pins"
  if [ "$form" = packed ]; then
    echo "$DEVLAB_TOFU_MAKER_DIR/$1/terraform-provider-$1_${version}_linux_$arch.zip"
  else
    echo "$DEVLAB_TOFU_MAKER_DIR/$1/$version/linux_$arch/terraform-provider-$1"
  fi
}

# devlab_tofu_provider_ok <provider>: its zip or its unpacked files are the pinned ones, and nothing else lies
# in its folder: another version there would be a newer choice for `tofu init`.
devlab_tofu_provider_ok() {
  local file pins version form zip folder dir=$DEVLAB_TOFU_MAKER_DIR/$1
  file=$(devlab_tofu_provider_file "$1") || return 1
  pins=$(devlab_tofu_pins "$1") || return 1
  read -r version form zip folder <<<"$pins"
  if [ "$form" = packed ]; then
    [ "$(find "$dir" -mindepth 1 2>/dev/null | wc -l)" = 1 ] &&
      echo "$zip  $file" | sha256sum -c --quiet - >/dev/null 2>&1
  else
    # <version> and linux_<cpu>, one of each.
    [ "$(find "$dir" -mindepth 1 -maxdepth 2 2>/dev/null | wc -l)" = 2 ] && [ -x "$file" ] &&
      [ "$(devlab_tofu_folder_sha "${file%/*}")" = "$folder" ]
  fi
}

# devlab_tofu_provider_get <provider>: downloads it and puts it in its place, instead of what is there.
# In a subshell with its own traps, so an interrupted run leaves nothing half unpacked behind.
devlab_tofu_provider_get() {
  (
    arch=$(devlab_sectools_by_arch amd64 arm64) || exit 1
    pins=$(devlab_tofu_pins "$1") || exit 1
    read -r version form zip folder <<<"$pins"
    file=$(devlab_tofu_provider_file "$1") || exit 1
    dir=$DEVLAB_TOFU_MAKER_DIR/$1
    name=terraform-provider-$1_${version}_linux_$arch.zip
    url=https://github.com/opentofu/terraform-provider-$1/releases/download/v$version/$name
    install -d -m 755 "$dir" || exit 1
    find "$dir" -mindepth 1 -delete || exit 1
    if [ "$form" = packed ]; then
      devlab_sectools_fetch "$url" "$zip" "$file" && chmod 644 "$file"
      exit
    fi
    tmp=$DEVLAB_TOFU_UNPACK_DIR
    trap 'rm -rf "${tmp:?}"' EXIT
    trap 'exit 1' INT TERM HUP
    # A run that was killed can't clean up after itself.
    rm -rf "${tmp:?}" && install -d -m 700 "$tmp" && install -d -m 755 "$tmp/files" || exit 1
    devlab_sectools_fetch "$url" "$zip" "$tmp/$name" || exit 1
    # Python is part of Ubuntu's cloud image, unzip isn't. All files stay: the pin and OpenTofu's
    # checksum in a lock file count every one of them.
    python3 -I -m zipfile -e "$tmp/$name" "$tmp/files" || exit 1
    chmod -R u=rwX,go=rX "$tmp/files" && chmod 755 "$tmp/files/${file##*/}" || exit 1
    if [ "$(devlab_tofu_folder_sha "$tmp/files")" != "$folder" ]; then
      echo "devlab: the files in $name do not match their pinned SHA-256; refusing them" >&2
      exit 1
    fi
    install -d -m 755 "$dir/$version" && mv "$tmp/files" "${file%/*}"
  )
}

# devlab_tofu_config: OpenTofu's settings, for every login of this VM: providers only from the folder
# above. Without a `direct` block it never asks a registry, also not for a provider that is missing here.
devlab_tofu_config() {
  local line=TF_CLI_CONFIG_FILE=$DEVLAB_TOFU_RC
  cat >"$DEVLAB_TOFU_RC" <<RC || return 1
# devlab: providers come from a folder on this machine, never from the internet.
provider_installation {
  filesystem_mirror {
    path = "$DEVLAB_TOFU_MIRROR"
  }
}
RC
  chmod 644 "$DEVLAB_TOFU_RC" || return 1
  grep -qxF "$line" /etc/environment 2>/dev/null && return 0
  # A last line without its newline would be joined with ours.
  if [ -s /etc/environment ] && [ -n "$(tail -c 1 /etc/environment)" ]; then
    echo >>/etc/environment || return 1
  fi
  echo "$line" >>/etc/environment
}

# devlab_tofu_install: the program, this VM's providers and the settings; downloads only what is missing.
devlab_tofu_install() {
  local arch sha provider
  arch=$(devlab_sectools_by_arch amd64 arm64) || return 1
  # First: `tofu version` below reads these settings too, and stops when a learner has broken them.
  devlab_tofu_config || return 1
  if [ "$(tofu version 2>/dev/null | head -n 1)" != "OpenTofu v$DEVLAB_TOFU_VERSION" ]; then
    sha=$(devlab_sectools_by_arch "$DEVLAB_TOFU_SHA256_amd64" "$DEVLAB_TOFU_SHA256_arm64") || return 1
    devlab_sectools_get \
      "https://github.com/opentofu/opentofu/releases/download/v$DEVLAB_TOFU_VERSION/tofu_${DEVLAB_TOFU_VERSION}_linux_$arch.tar.gz" \
      "$sha" tofu tofu || return 1
  fi
  for provider in $DEVLAB_TOFU_PROVIDERS; do
    devlab_tofu_provider_ok "$provider" || devlab_tofu_provider_get "$provider" || return 1
  done
}

# devlab_tofu_selftest: each provider is the pinned one, and in a network namespace without any network
# `tofu init` finds it and `tofu validate` can start it.
devlab_tofu_selftest() {
  local provider pins ready=
  for provider in $DEVLAB_TOFU_PROVIDERS; do
    if ! devlab_tofu_provider_ok "$provider"; then
      echo "devlab: the OpenTofu provider $provider is not the pinned one" >&2
      return 1
    fi
    pins=$(devlab_tofu_pins "$provider") || return 1
    devlab_tofu_try "$provider" "${pins%% *}" || return 1
    ready="$ready the provider $provider ${pins%% *},"
  done
  echo "devlab: OpenTofu $DEVLAB_TOFU_VERSION ready, with$ready offline"
}

# devlab_tofu_try <provider> <version>: init and validate for one provider, in a folder of its own.
devlab_tofu_try() {
  (
    case $1 in
    kubernetes) resource='resource "kubernetes_namespace_v1" "test" {
  metadata { name = "test" }
}' ;;
    aws) resource='resource "aws_s3_bucket" "test" {
  bucket = "test"
}' ;;
    google) resource='resource "google_service_account" "test" {
  account_id = "test-account"
}' ;;
    *) exit 1 ;;
    esac
    dir=$(mktemp -d) || exit 1
    trap 'find "$dir" -delete' EXIT
    trap 'exit 1' INT TERM HUP
    cat >"$dir/main.tf" <<TF || exit 1
terraform {
  required_providers {
    $1 = {
      source  = "hashicorp/$1"
      version = "$2"
    }
  }
}
$resource
TF
    if ! out=$(cd "$dir" && unshare -n tofu init -input=false -no-color 2>&1 &&
      unshare -n tofu validate -no-color 2>&1); then
      echo "devlab: OpenTofu doesn't work without the internet:" >&2
      printf '%s\n' "$out" | tail -n 15 >&2
      exit 1
    fi
  )
}
