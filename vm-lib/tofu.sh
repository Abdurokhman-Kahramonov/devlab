#!/usr/bin/env bash
# devlab helpers for OpenTofu (decisions D70, D71), installed at /opt/devlab/lib/tofu.sh in every VM:
# the program and one provider, hashicorp/kubernetes in OpenTofu's own build, both from GitHub releases
# and pinned by SHA-256. The provider lies in a folder of this VM, and /etc/tofu.rc allows only that
# folder, so `tofu init` never asks a provider registry (a registry *module* in the code still makes it
# ask the internet: the labs use none). vms/cap-cloud-init.yaml installs it (capstone.sh); a
# setup calls devlab_tofu_install again, which does nothing when all is there. Every step returns on
# failure by itself, so the helpers are safe in `if` / `||`.

# For devlab_sectools_get, _fetch and _by_arch: a pinned download.
# shellcheck source=/dev/null
source "$(dirname "${BASH_SOURCE[0]}")/sectools.sh"

# Pinned versions (2026-12-23). Bump by PR, and repeat these checks. The SHA-256 equal the releases' own
# SHA256SUMS files and GitHub's digest of each file. OpenTofu's checksum file is signed (2026-12-22 15:02
# UTC), checked with cosign 3.1.7 inside a lab VM ("Verified OK"; another branch as identity is refused):
#   cosign verify-blob --certificate-oidc-issuer https://token.actions.githubusercontent.com \
#     --certificate-identity https://github.com/opentofu/opentofu/.github/workflows/release.yml@refs/heads/v1.13 \
#     --signature tofu_1.13.13_SHA256SUMS.sig --certificate tofu_1.13.13_SHA256SUMS.pem tofu_1.13.13_SHA256SUMS
# The provider's release has a GPG signature by OpenTofu's own key; only its checksums were compared.
DEVLAB_TOFU_VERSION=1.13.13
DEVLAB_TOFU_SHA256_amd64=a3abfbe70027d0fe860b3c47d8fb4cdc7c306a74cc7ffaf1761cd7a99234088f
DEVLAB_TOFU_SHA256_arm64=379df860e3b0961bb78d25762a6ef2b670a461cf40df4da9684221b4d9625a8e
DEVLAB_TOFU_KUBERNETES_VERSION=3.6.0
DEVLAB_TOFU_KUBERNETES_SHA256_amd64=b4166b0d00a41cd86e84ef6ef9c9979b401f7d0cdf328f846d28b285dd1d0b45
DEVLAB_TOFU_KUBERNETES_SHA256_arm64=8f99dde953cd2f08af356bb0864cf4f21eae5b25a0d9e9f606e12432a3ec246d

# OpenTofu's folder layout for a mirror: <registry>/<maker>/<provider>/<the release's zip file>.
DEVLAB_TOFU_MIRROR=/usr/local/share/devlab/tofu-providers
DEVLAB_TOFU_KUBERNETES_DIR=$DEVLAB_TOFU_MIRROR/registry.opentofu.org/hashicorp/kubernetes
DEVLAB_TOFU_RC=/etc/tofu.rc
export TF_CLI_CONFIG_FILE=$DEVLAB_TOFU_RC

# devlab_tofu_provider_file: where the provider's zip lies for this VM's CPU.
devlab_tofu_provider_file() {
  local arch
  arch=$(devlab_sectools_by_arch amd64 arm64) || return 1
  echo "$DEVLAB_TOFU_KUBERNETES_DIR/terraform-provider-kubernetes_${DEVLAB_TOFU_KUBERNETES_VERSION}_linux_$arch.zip"
}

# devlab_tofu_provider_ok: the provider's zip is the pinned file, and the only one in its folder:
# another version there would be a newer choice for `tofu init`.
devlab_tofu_provider_ok() {
  local file sha
  file=$(devlab_tofu_provider_file) || return 1
  sha=$(devlab_sectools_by_arch "$DEVLAB_TOFU_KUBERNETES_SHA256_amd64" \
    "$DEVLAB_TOFU_KUBERNETES_SHA256_arm64") || return 1
  echo "$sha  $file" | sha256sum -c --quiet - >/dev/null 2>&1 &&
    [ "$(find "$DEVLAB_TOFU_KUBERNETES_DIR" -mindepth 1 | wc -l)" = 1 ]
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

# devlab_tofu_install: the program, the provider and the settings; downloads only what is missing.
devlab_tofu_install() {
  local arch sha file
  arch=$(devlab_sectools_by_arch amd64 arm64) || return 1
  # First: `tofu version` below reads these settings too, and stops when a learner has broken them.
  devlab_tofu_config || return 1
  if [ "$(tofu version 2>/dev/null | head -n 1)" != "OpenTofu v$DEVLAB_TOFU_VERSION" ]; then
    sha=$(devlab_sectools_by_arch "$DEVLAB_TOFU_SHA256_amd64" "$DEVLAB_TOFU_SHA256_arm64") || return 1
    devlab_sectools_get \
      "https://github.com/opentofu/opentofu/releases/download/v$DEVLAB_TOFU_VERSION/tofu_${DEVLAB_TOFU_VERSION}_linux_$arch.tar.gz" \
      "$sha" tofu tofu || return 1
  fi
  if ! devlab_tofu_provider_ok; then
    sha=$(devlab_sectools_by_arch "$DEVLAB_TOFU_KUBERNETES_SHA256_amd64" \
      "$DEVLAB_TOFU_KUBERNETES_SHA256_arm64") || return 1
    file=$(devlab_tofu_provider_file) || return 1
    install -d -m 755 "$DEVLAB_TOFU_KUBERNETES_DIR" || return 1
    find "$DEVLAB_TOFU_KUBERNETES_DIR" -mindepth 1 -delete || return 1
    devlab_sectools_fetch \
      "https://github.com/opentofu/terraform-provider-kubernetes/releases/download/v$DEVLAB_TOFU_KUBERNETES_VERSION/${file##*/}" \
      "$sha" "$file" || return 1
    chmod 644 "$file" || return 1
  fi
}

# devlab_tofu_selftest: in a network namespace without any network, `tofu init` finds the provider and
# `tofu validate` can start it.
devlab_tofu_selftest() {
  (
    dir=$(mktemp -d) || exit 1
    trap 'find "$dir" -delete' EXIT
    trap 'exit 1' INT TERM HUP
    cat >"$dir/main.tf" <<TF || exit 1
terraform {
  required_providers {
    kubernetes = {
      source  = "hashicorp/kubernetes"
      version = "$DEVLAB_TOFU_KUBERNETES_VERSION"
    }
  }
}
resource "kubernetes_namespace_v1" "test" {
  metadata { name = "test" }
}
TF
    if ! out=$(cd "$dir" && unshare -n tofu init -input=false -no-color 2>&1 &&
      unshare -n tofu validate -no-color 2>&1); then
      echo "devlab: OpenTofu doesn't work without the internet:" >&2
      printf '%s\n' "$out" | tail -n 15 >&2
      exit 1
    fi
    echo "devlab: OpenTofu $DEVLAB_TOFU_VERSION ready, with the provider kubernetes" \
      "$DEVLAB_TOFU_KUBERNETES_VERSION, offline"
  )
}
