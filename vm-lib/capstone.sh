#!/usr/bin/env bash
# devlab helpers for the `cap` VM (the Capstone, module 9; D68-D80), installed at
# /opt/devlab/lib/capstone.sh: everything of `ci` but Go and Jenkins (Gitea under its name `ci`, its
# runner, Docker, a one-node cluster, Module 8's tools), and with it Java 21, Maven with the shop's
# files, OpenTofu, the images of PostgreSQL, Prometheus and Alertmanager for the cluster, and Module 7's
# pager. vms/cap-cloud-init.yaml runs devlab_cap_provision once; all of it is part of `clean`, so no lab
# needs the internet. Lab setups call devlab_cap_reset. Every step returns on failure by itself, so the
# helpers are safe in `if` / `||`.

# shellcheck source=/dev/null
source "$(dirname "${BASH_SOURCE[0]}")/gitea.sh"
# For the pipeline of acme/shop, and for devlab_check_alone. Like gitea.sh, it sets the cluster's settings
# to those of `ci`, so every helper is sourced here, before the settings below.
# shellcheck source=/dev/null
source "$(dirname "${BASH_SOURCE[0]}")/hello-repo.sh"
# shellcheck source=/dev/null
source "$(dirname "${BASH_SOURCE[0]}")/sectools.sh"
# shellcheck source=/dev/null
source "$(dirname "${BASH_SOURCE[0]}")/tofu.sh"
# For the shop's source and its Maven files (devlab_sec_*).
# shellcheck source=/dev/null
source "$(dirname "${BASH_SOURCE[0]}")/sec.sh"
# For the pager.
# shellcheck source=/dev/null
source "$(dirname "${BASH_SOURCE[0]}")/mon.sh"

# Settings of the helpers above for this VM. A script that sources capstone.sh sources none of them again
# after it: they would go back to the settings of `ci`.
# shellcheck disable=SC2034 # k8s.sh, gitea.sh and sec.sh read them
{
  DEVLAB_CI_GO=no
  DEVLAB_CI_CLUSTER=fresh
  DEVLAB_K8S_LIBRARY_IMAGES=("alpine:3.25" "postgres:17-alpine")
  DEVLAB_K8S_HTTPS=yes
  # Where pods find this VM: Gitea, and the pager, which listens on this address only. Without the
  # setting it would be 172.28.1.0, which looks like a mistake in a learner's NetworkPolicy.
  DEVLAB_K8S_GATEWAY=172.28.0.1
  DEVLAB_K8S_JAVA=no
  DEVLAB_SEC_MAVEN_TESTS=yes
}

# Prometheus and Alertmanager for the cluster (D76), the versions of mon.sh, by multi-arch index digest
# (2026-12-23, the digest that Docker Hub's registry gives for the tag). Docker Hub first, then Google's
# public mirror of it, as D67. "<tag> <digest> <source>..."
DEVLAB_CAP_IMAGES=(
  "prom/prometheus:v3.13.7 sha256:51c6c8c4b7866c76507995b1a16559e32ea8e96a75f77aba60d681ff40a973b9 docker.io/prom/prometheus mirror.gcr.io/prom/prometheus"
  "prom/alertmanager:v0.35.1 sha256:4e3d029e69c7f61dd53a2b31a3dc427a2b81736cffca185c0854075e07969e36 docker.io/prom/alertmanager mirror.gcr.io/prom/alertmanager"
)
# The shop's base image, in Docker itself, for `docker build` in the pipeline without the internet. Ubuntu
# 22.04 ("jammy"), not docker.sh's 21-jre-noble: on the pinned database of sectools.sh this one has no
# HIGH/CRITICAL finding with a fix, and noble has 5 (the newest noble of 2026-12-21 still 2, resolute 6,
# alpine 16), so a correct pipeline could never get past its own scan (9.2). devlab_cap_selftest tests
# that, so a bump of either one that breaks it shows. A Docker Official Image: its sources are docker.sh's.
DEVLAB_CAP_JAVA="eclipse-temurin:21-jre-jammy"
DEVLAB_CAP_JAVA_DIGEST=sha256:c49679030e6d840bd2ec87f6f0fe4bef44f788db4b80128c2b09f71563aa1a7f
# The shop's name for people (D77): the cluster's port 443 (and 80) on this VM.
DEVLAB_CAP_SHOP_NAME=shop.test

# ---------------------------------------------------------------------------------------------
# Provision and reset

# devlab_cap_uptime: seconds since the boot. Not $SECONDS: that follows the clock, which jumps (by
# hours, seen in the spike) when a new VM first asks a time server.
devlab_cap_uptime() { cut -d. -f1 /proc/uptime; }

# devlab_cap_step <what> <command...>: runs it and says how long it took and how much came in.
devlab_cap_step() {
  local what=$1 start dev before now
  start=$(devlab_cap_uptime)
  shift
  dev=$(devlab_default_dev)
  before=$(cat "/sys/class/net/$dev/statistics/rx_bytes" 2>/dev/null || echo 0)
  if ! "$@"; then
    echo "devlab: $what: failed after $(($(devlab_cap_uptime) - start)) s" >&2
    return 1
  fi
  now=$(cat "/sys/class/net/$dev/statistics/rx_bytes" 2>/dev/null || echo 0)
  echo "devlab: $what: $(($(devlab_cap_uptime) - start)) s, $(((now - before) / 1000000)) MB"
}

# devlab_cap_images: the shop's base image into Docker, Prometheus and Alertmanager into the cluster's
# registry, and their test programs (promtool, amtool) onto the VM.
devlab_cap_images() {
  local entry ref digest container rc=0
  local -a sources
  devlab_docker_pull "$DEVLAB_CAP_JAVA" "$DEVLAB_CAP_JAVA_DIGEST" || return 1
  devlab_k8s_registry writable || return 1
  for entry in "${DEVLAB_CAP_IMAGES[@]}"; do
    read -r ref digest entry <<<"$entry"
    read -ra sources <<<"$entry"
    devlab_docker_pull "$ref" "$digest" "${sources[@]}" || return 1
    container=$(docker create --pull=never "$ref") || return 1
    case "$ref" in
    prom/prometheus:*) docker cp -q "$container:/bin/promtool" /usr/local/bin/promtool || rc=1 ;;
    prom/alertmanager:*) docker cp -q "$container:/bin/amtool" /usr/local/bin/amtool || rc=1 ;;
    esac
    docker rm -f "$container" >/dev/null
    [ "$rc" = 0 ] || return 1
    devlab_k8s_push "$ref" || return 1
  done
  chown root:root /usr/local/bin/{promtool,amtool} && chmod 755 /usr/local/bin/{promtool,amtool} || return 1
  devlab_k8s_registry readonly
}

# devlab_cap_fixable <image>: how many HIGH or CRITICAL findings with a fix the image's system packages
# have (D75: only these; without --pkg-types, Trivy wants its Java database as soon as it meets a jar).
devlab_cap_fixable() {
  local out
  out=$(devlab_trivy_scan "$1" --pkg-types os --scanners vuln --severity HIGH,CRITICAL \
    --ignore-unfixed --format json) || return 1
  jq '[.Results[]?.Vulnerabilities[]?] | length' <<<"$out"
}

# devlab_cap_selftest: on the pinned database the shop's base image has no such finding. On an unpinned
# one the number is only shown: a new CVE may have come since.
devlab_cap_selftest() {
  local count state
  state=$(devlab_trivy_db_state)
  if ! count=$(devlab_cap_fixable "$DEVLAB_CAP_JAVA"); then
    echo "devlab's own test of the shop's base image failed on this VM: Trivy can't scan it; please report" \
      "it." >&2
    return 1
  fi
  echo "devlab: $DEVLAB_CAP_JAVA ($state database): $count HIGH/CRITICAL with a fix"
  if [ "$state" = pinned ] && [ "$count" != 0 ]; then
    echo "devlab's own test of the shop's base image failed on this VM: it has holes, so the pipeline of" \
      "the labs would always be red; please report it." >&2
    return 1
  fi
}

# devlab_cap_tools: Module 8's tools (Trivy with its database, SOPS, age, gitleaks). As on `ci` (D65),
# a failed download doesn't fail the first boot: devlab_cap_reset gets what is missing.
devlab_cap_tools() {
  if ! devlab_sectools_install || ! devlab_sectools_selftest || ! devlab_cap_selftest; then
    echo "devlab: WARNING: the scan and secret tools are not complete on this VM; the Start of a lab" \
      "downloads what is missing (about 0.3 GB each time)." >&2
  fi
}

# devlab_cap_pager: the pager of 7.6 on DEVLAB_K8S_GATEWAY, stopped and with no messages.
devlab_cap_pager() {
  # Without an address, it would listen on all of them.
  local address=${DEVLAB_K8S_GATEWAY:?the address of the pager}
  systemctl disable --now pager >/dev/null 2>&1 || true
  # A masked service is a link to /dev/null in the place of its file.
  systemctl unmask pager >/dev/null 2>&1 || true
  rm -rf /var/lib/pager /etc/systemd/system/pager.service /etc/systemd/system/pager.service.d
  devlab_mon_pager_service || return 1
  install -d -m 755 /etc/systemd/system/pager.service.d || return 1
  # The address exists once Docker has made the nodes' network: until then, try again.
  cat >/etc/systemd/system/pager.service.d/devlab-cap.conf <<UNIT || return 1
[Unit]
After=docker.service
StartLimitIntervalSec=0

[Service]
Environment=PAGER_ADDRESS=$address
# Only for the cluster, also if another machine finds a route to that address. Not from the VM itself:
# Docker gives such a request the VM's eth0 address, which changes. Read /var/lib/pager/messages.
IPAddressDeny=any
IPAddressAllow=localhost $DEVLAB_K8S_SUBNET
UNIT
  systemctl daemon-reload
}

# devlab_cap_packages: Java, Maven and openssl.
devlab_cap_packages() {
  devlab_apt_install --no-upgrade openjdk-21-jdk-headless maven openssl
}

# devlab_cap_provision: everything, once, from cloud-init.
devlab_cap_provision() {
  local name
  # Its own name too: git looks it up in every checkout of the runner, and without the internet each
  # of these waits 20 s for an answer (seen in the spike).
  for name in cap "$DEVLAB_CAP_SHOP_NAME"; do
    grep -qE "[[:space:]]$name\$" /etc/hosts || echo "127.0.0.1 $name" >>/etc/hosts
  done
  devlab_cap_step "Gitea, its runner and the cluster" devlab_ci_provision || return 1
  devlab_cap_step "The images of Java, Prometheus and Alertmanager" devlab_cap_images || return 1
  devlab_cap_step "Java and Maven" devlab_cap_packages || return 1
  devlab_cap_step "the shop's Maven files" devlab_sec_maven_cache || return 1
  devlab_cap_step "OpenTofu" devlab_tofu_install || return 1
  devlab_tofu_selftest || return 1
  devlab_cap_step "Trivy, gitleaks, SOPS, age" devlab_cap_tools || return 1
  devlab_cap_pager || return 1
  echo "devlab: cap ready"
}

# devlab_cap_reset: for setup scripts. Gitea, its registry and the runner as in `clean`, a cluster that
# no lab has used, OpenTofu and Module 8's tools as here, fresh Maven files for the runner and the
# learner, the pager stopped and empty, and nothing left in the learner's folders.
devlab_cap_reset() {
  devlab_cap_stop_left
  # The checks' faults and their timers: these must not reach the new cluster. Their notes go in devlab_ci_reset.
  devlab_cap_unit_stop devlab-cap-requests
  devlab_cap_unit_stop devlab-cap-errors-off
  devlab_cap_unit_stop devlab-cap-shop-back
  devlab_cap_unit_stop devlab-cap-free-end
  devlab_cap_unit_stop devlab-cap-walls-back
  devlab_cap_outside off
  # A learner may have stopped it, and nothing below works without it.
  systemctl start docker || return 1
  devlab_ci_reset || return 1
  # Nothing else removes it, and it grows with every push of every lab here. Each push has a new jar, so an
  # old cache saves nothing.
  docker builder prune -a -f >/dev/null 2>&1 || true
  devlab_sectools_ci || return 1
  # No download while the image is there; a learner may have removed it.
  devlab_docker_pull "$DEVLAB_CAP_JAVA" "$DEVLAB_CAP_JAVA_DIGEST" || return 1
  devlab_cap_selftest || return 1
  devlab_tofu_install || return 1
  devlab_sec_maven_repo gitea-runner || return 1
  devlab_sec_maven_repo learner || return 1
  devlab_cap_pager || return 1
  rm -rf /home/learner/infra /home/learner/shop /home/learner/secrets /home/learner/backup \
    /home/learner/ca /home/learner/runbook.md /home/learner/.terraform.d /home/learner/.config/sops \
    /home/learner/.config/opentofu /home/learner/.config/infra.env /home/learner/.docker/config.json \
    "${DEVLAB_CAP_DIR:?}" "${DEVLAB_CAP_SHOP_STATE:?}" "${DEVLAB_CAP_WALLS_LEFT:?}"
}

# ---------------------------------------------------------------------------------------------
# acme/infra: the platform as code (D70-D72, D74)

DEVLAB_CAP_INFRA=acme/infra
# Where OpenTofu's state is: the README of 9.1 fixes this address, and 9.5 needs it again.
DEVLAB_CAP_STATE_URL=$DEVLAB_GITEA_URL/api/packages/acme/terraform/state/platform

# devlab_cap_infra_files <dir>: what acme/infra holds before the learner's first commit.
devlab_cap_infra_files() {
  local dir=$1
  install -d "$dir" || return 1
  cat >"$dir/versions.tf" <<TF || return 1
terraform {
  required_providers {
    kubernetes = {
      source  = "hashicorp/kubernetes"
      version = "$DEVLAB_TOFU_KUBERNETES_VERSION"
    }
  }
}

provider "kubernetes" {
  config_path = "~/.kube/config"
}

# The value comes from TF_VAR_state_passphrase in ~/.config/infra.env, never from this repository.
variable "state_passphrase" {
  description = "Closes and opens the state"
  type        = string
  sensitive   = true
}
TF
  # The checksums (h1) of the pinned provider for both CPU types, as `tofu providers lock` writes them
  # from both zips: `tofu init` from a folder adds only the one of its own computer. A bump of the
  # provider makes them again.
  cat >"$dir/.terraform.lock.hcl" <<TF || return 1
# This file is maintained automatically by "tofu init".
# Manual edits may be lost in future updates.

provider "registry.opentofu.org/hashicorp/kubernetes" {
  version     = "$DEVLAB_TOFU_KUBERNETES_VERSION"
  constraints = "$DEVLAB_TOFU_KUBERNETES_VERSION"
  hashes = [
    "h1:/jKOLx/bBsIps9M3jvRKSOm3VpfOfIduufJDEOLXMZk=",
    "h1:Uf38uxqfGRhexooGFqSk2NB1pCU663sAUC1vxhryAAk=",
  ]
}
TF
  cat >"$dir/.gitignore" <<'FILE' || return 1
# Downloaded by tofu init
.terraform/
# A state on this computer, or a saved plan: everybody could read what is in them
*.tfstate
*.tfstate.*
*.tfplan
*.plan
tfplan
plan.out
FILE
  cat >"$dir/README.md" <<'FILE'
# The platform of Acme Tea Co.

What the cluster needs before the shop can run: namespaces, limits, logins. Described in OpenTofu.

- People change it: edit, `tofu plan`, read the plan, `tofu apply`, commit, push.
- The login for the state and its passphrase are in `~/.config/infra.env` on your computer. Never here.
FILE
}

# devlab_cap_infra_start: the start of 9.1, for a VM after devlab_cap_reset: the organization acme with
# the repository infra and the learner as an owner, the clone ~/infra, the learner's
# ~/.config/infra.env, and the namespace `shop` as "the old admin" made it by hand.
devlab_cap_infra_start() {
  local team token dir rc=0
  devlab_gitea_api POST /orgs '{"username":"acme","visibility":"public"}' >/dev/null || return 1
  # Team 1 of a new organization is its owners.
  team=$(devlab_gitea_api GET /orgs/acme/teams | jq -r '.[0].id') || return 1
  devlab_gitea_api PUT "/teams/$team/members/learner" || return 1
  devlab_gitea_api POST /orgs/acme/repos '{"name":"infra","default_branch":"main"}' >/dev/null || return 1
  dir=$(mktemp -d) || return 1
  { devlab_cap_infra_files "$dir" && git init -q -b main "$dir" && git -C "$dir" add -A &&
    git -C "$dir" -c user.name=devlab -c user.email=devlab@ci.invalid commit -q -m "Start of the platform" &&
    devlab_gitea_git "$dir" push -q "$DEVLAB_GITEA_URL/$DEVLAB_CAP_INFRA" main; } || rc=1
  rm -rf "$dir"
  [ "$rc" = 0 ] || return 1

  token=$(devlab_gitea admin user generate-access-token --username learner --token-name infra \
    --scopes write:package --raw) || return 1
  # As the learner and closed from the first moment; the values are in no command line.
  # shellcheck disable=SC2016 # expands as the learner
  runuser -u learner -- env HOME=/home/learner bash -c '
    umask 077; mkdir -p ~/.config && rm -f ~/.config/infra.env && cat >~/.config/infra.env' <<FILE || return 1
# For tofu in ~/infra. The only place for these values: never into Git, a chat or a ticket.
# The login for the state in Gitea: a token that may read and write packages, nothing else.
export TF_HTTP_USERNAME=learner
export TF_HTTP_PASSWORD=$token
# The passphrase that closes the state. Without it, nobody can open the state again.
export TF_VAR_state_passphrase=$(openssl rand -hex 24)
FILE
  sudo -iu learner bash -s "$DEVLAB_GITEA_LEARNER_PASSWORD" <<'LEARNER' || return 1
set -e
(umask 077; rm -f ~/.git-credentials; printf 'http://learner:%s@ci:3000\n' "$1" >~/.git-credentials)
git config --global user.name Learner
git config --global user.email learner@ci.invalid
git config --global credential.helper store
git config --global init.defaultBranch main
git config --global pull.rebase false
rm -rf ~/infra
git clone -q http://ci:3000/acme/infra ~/infra
line='if [ -r ~/.config/infra.env ]; then . ~/.config/infra.env; fi'
grep -qsxF "$line" ~/.bashrc || printf '\n# The login and the passphrase for tofu\n%s\n' "$line" >>~/.bashrc
LEARNER

  kubectl create namespace shop >/dev/null || return 1
  kubectl -n shop create configmap price-list --from-literal=currency=EUR \
    --from-literal=coffee-mug=8.50 --from-literal=price-list-id="$(openssl rand -hex 8)" >/dev/null
}

# devlab_cap_infra_code <dir>: the reference code of 9.1, on which 9.2 to 9.5 build. No `import` block:
# 9.5 starts with an empty cluster, where one would fail.
devlab_cap_infra_code() {
  local dir=$1
  cat >"$dir/state.tf" <<TF || return 1
# The state is in Gitea, with a lock, and encrypted before it leaves this computer.
terraform {
  backend "http" {
    address        = "$DEVLAB_CAP_STATE_URL"
    lock_address   = "$DEVLAB_CAP_STATE_URL/lock"
    unlock_address = "$DEVLAB_CAP_STATE_URL/lock"
    lock_method    = "POST"
    unlock_method  = "DELETE"
  }

  encryption {
    key_provider "pbkdf2" "main" {
      passphrase = var.state_passphrase
    }
    method "aes_gcm" "main" {
      keys = key_provider.pbkdf2.main
    }
    state {
      method   = method.aes_gcm.main
      enforced = true
    }
    plan {
      method   = method.aes_gcm.main
      enforced = true
    }
  }
}
TF
  cat >"$dir/shop.tf" <<'TF' || return 1
resource "kubernetes_namespace_v1" "shop" {
  metadata {
    name = "shop"
    labels = {
      # No privileged pods, no folders of the node.
      "pod-security.kubernetes.io/enforce" = "baseline"
    }
  }

  # With the namespace, everything in it would go.
  lifecycle {
    prevent_destroy = true
  }
}

resource "kubernetes_resource_quota_v1" "shop" {
  metadata {
    name      = "shop"
    namespace = kubernetes_namespace_v1.shop.metadata[0].name
  }
  spec {
    hard = {
      "limits.memory"   = "2560Mi"
      "requests.memory" = "2560Mi"
      "pods"            = "10"
      # Both would open ports of the node.
      "services.loadbalancers" = "0"
      "services.nodeports"     = "0"
    }
  }
}

resource "kubernetes_limit_range_v1" "shop" {
  metadata {
    name      = "shop"
    namespace = kubernetes_namespace_v1.shop.metadata[0].name
  }
  spec {
    limit {
      type            = "Container"
      default         = { memory = "128Mi" }
      default_request = { memory = "64Mi" }
    }
  }
}
TF
  cat >"$dir/deployer.tf" <<'TF' || return 1
# The login of the pipeline: it delivers the shop and can't change the platform.
resource "kubernetes_service_account_v1" "deployer" {
  metadata {
    name      = "deployer"
    namespace = kubernetes_namespace_v1.shop.metadata[0].name
  }
}

locals {
  # API group = what the pipeline may read and write there
  deployer_writes = {
    ""                          = ["services", "configmaps", "secrets", "persistentvolumeclaims"]
    "apps"                      = ["deployments", "statefulsets"]
    "networking.k8s.io"         = ["ingresses"]
    "traefik.io"                = ["ingressroutes", "middlewares"]
    "gateway.networking.k8s.io" = ["httproutes"]
  }
  # ... and what it may only read
  deployer_reads = {
    ""     = ["pods", "pods/log", "events"]
    "apps" = ["replicasets"]
  }
}

resource "kubernetes_role_v1" "deployer" {
  metadata {
    name      = "deployer"
    namespace = kubernetes_namespace_v1.shop.metadata[0].name
  }

  dynamic "rule" {
    for_each = local.deployer_writes
    content {
      api_groups = [rule.key]
      resources  = rule.value
      verbs      = ["get", "list", "watch", "create", "update", "patch", "delete"]
    }
  }

  dynamic "rule" {
    for_each = local.deployer_reads
    content {
      api_groups = [rule.key]
      resources  = rule.value
      verbs      = ["get", "list", "watch"]
    }
  }
}

resource "kubernetes_role_binding_v1" "deployer" {
  metadata {
    name      = "deployer"
    namespace = kubernetes_namespace_v1.shop.metadata[0].name
  }
  role_ref {
    api_group = "rbac.authorization.k8s.io"
    kind      = "Role"
    name      = kubernetes_role_v1.deployer.metadata[0].name
  }
  subject {
    kind      = "ServiceAccount"
    name      = kubernetes_service_account_v1.deployer.metadata[0].name
    namespace = kubernetes_namespace_v1.shop.metadata[0].name
  }
}
TF
  cat >"$dir/monitoring.tf" <<'TF'
resource "kubernetes_namespace_v1" "monitoring" {
  metadata {
    name = "monitoring"
    labels = {
      "pod-security.kubernetes.io/enforce" = "baseline"
    }
  }
}
TF
}

# devlab_cap_infra_finish: from the start to the end of 9.1, as the learner: the code above, the
# namespace imported, everything applied, committed and pushed.
devlab_cap_infra_finish() {
  local dir rc=0
  dir=$(mktemp -d) || return 1
  { chmod 755 "$dir" && devlab_cap_infra_code "$dir"; } || return 1
  sudo -iu learner bash -s "$dir" <<'LEARNER' || rc=1
set -euo pipefail
. ~/.config/infra.env
export TF_CLI_CONFIG_FILE=/etc/tofu.rc
cd ~/infra
git switch -q main
git pull -q
cp "$1"/*.tf .
tofu init -input=false -no-color >/dev/null
if ! tofu state list 2>/dev/null | grep -qxF kubernetes_namespace_v1.shop; then
  tofu import -input=false -no-color kubernetes_namespace_v1.shop shop >/dev/null
fi
tofu apply -input=false -auto-approve -no-color | grep -E '^Apply complete'
git add -A
git diff --cached --quiet || git commit -q -m "The platform of the shop: limits, pod security, the pipeline's login"
git push -q
LEARNER
  rm -rf "$dir"
  return "$rc"
}

# devlab_cap_with_infra: for the setups of 9.2 to 9.5, after devlab_cap_reset: the end of 9.1.
devlab_cap_with_infra() {
  devlab_cap_infra_start && devlab_cap_infra_finish
}

# ---------------------------------------------------------------------------------------------
# acme/shop: the start and the end of 9.2 ("pipeline"). 9.3 to 9.5 build on the end.

DEVLAB_CAP_SHOP=acme/shop
# For root only: what the learner gets as files in ~/secrets, and the teammate's age key.
DEVLAB_CAP_SHOP_STATE=/var/lib/devlab/cap-shop

# devlab_cap_shop_settings: from here on, hello-repo.sh works for acme/shop and the namespace shop. The
# functions below call it themselves; a check calls it once, before devlab_hello_check_trap.
# shellcheck disable=SC2034 # hello-repo.sh reads them
devlab_cap_shop_settings() {
  export DEVLAB_HELLO=$DEVLAB_CAP_SHOP
  DEVLAB_HELLO_FIRST_COMMIT="The shop, with its tests"
  DEVLAB_HELLO_NAMESPACES=(shop)
  # The pipeline applies whole manifests, so more than the image can change.
  DEVLAB_HELLO_PUT_BACK=template
}

# devlab_cap_shop_room: makes room when the VM's disk is more than 80 percent full, for a check. Every push
# leaves about 130 MB: the build cache, the runner's copy of the image and the one in the registry. At about
# 90 percent, k3s stops pods. Only what can be had again goes: old build cache (the newest 2 GB stay, or an
# image that is built with Maven would download everything again), and the runner's copies of images that the
# registry has under the same tag. Says what it did, with info() of check.sh. Non-zero: k3s has stopped pods
# and starts none, so a check would only do harm.
devlab_cap_shop_room() {
  local used tag images cache count=0 gone=""
  used=$(devlab_cap_disk_used)
  if [ "$used" -gt 80 ]; then
    # The last line of its answer: "Total:  1.2GB".
    cache=$(docker builder prune -a -f --max-used-space 2GB 2>/dev/null | awk '$1 == "Total:" { print $2 }')
    if images=$(devlab_hello_images); then
      while read -r tag; do
        if grep -qxF -- "$tag" <<<"$images" && docker image rm "ci:3000/$DEVLAB_CAP_SHOP:$tag" >/dev/null 2>&1; then
          count=$((count + 1))
        fi
      done < <(docker image ls --format '{{.Tag}}' "ci:3000/$DEVLAB_CAP_SHOP" | grep -xE '[0-9a-f]{40}')
    fi
    if [ -n "$cache" ] && [ "$cache" != 0B ]; then gone="$cache of Docker's old build cache"; fi
    if [ "$count" -gt 0 ]; then
      gone="${gone:+$gone and }$count of Docker's copies of the shop's images (the registry still has them)"
    fi
    if [ -n "$gone" ]; then
      info "The VM's disk was $used percent full, so the check has removed $gone. Now it is $(devlab_cap_disk_used) percent."
    else
      info "The VM's disk is $used percent full, and the check found nothing that it could remove. What takes the room: df -h / and docker system df"
    fi
  fi
  if devlab_cap_disk_pressure; then return 1; fi
  return 0
}
# devlab_cap_disk_pressure: true, with an INFO, when k3s says that the disk is too full.
devlab_cap_disk_pressure() {
  kubectl --request-timeout=10s get nodes -o json 2>/dev/null |
    jq -e 'any(.items[].status.conditions[]?; .type == "DiskPressure" and .status == "True")' >/dev/null || return 1
  info "k3s says that the disk is too full (DiskPressure), and starts no pods until about five minutes after there is room again. Then click Check again. What takes the room: df -h / and docker system df"
}
# devlab_cap_database_starts: true while the database's pod is ending or younger than 90 seconds. Then the shop's pods
# need more time.
devlab_cap_database_starts() {
  timeout 15 kubectl -n shop get pod postgres-0 --ignore-not-found -o json 2>/dev/null |
    jq -e '.metadata.deletionTimestamp != null or now - (.metadata.creationTimestamp | fromdate) < 90' >/dev/null 2>&1
} 9>&-
devlab_cap_disk_used() { df --output=pcent / | tail -n 1 | tr -dc 0-9; }

# devlab_cap_shop_secret <name>: a secret of acme/shop for its pipeline; the value comes from stdin, so it
# is in no command line.
devlab_cap_shop_secret() {
  local value
  value=$(cat)
  [ -n "$value" ] || return 1
  printf %s "$value" | jq -Rs '{data: .}' | curl -fsS -m 30 -X PUT -H 'Content-Type: application/json' --data-binary @- \
    -K <(printf 'header = "Authorization: token %s"\n' "$(cat "$DEVLAB_GITEA_STATE/token")") \
    "$DEVLAB_GITEA_URL/api/v1/repos/$DEVLAB_CAP_SHOP/actions/secrets/$1"
}

# devlab_cap_shop_files <dir>: the first commit of acme/shop: source, tests, Dockerfile, manifests and a
# pipeline that only tests. The Java code is in the form that Spotless wants, or `mvn verify` is red.
devlab_cap_shop_files() {
  local dir=$1
  devlab_sec_shop_src "$dir" || return 1
  install -d "$dir/src/test/java/dev/devlab/shop" "$dir/k8s" "$dir/keys" "$dir/.github/workflows" || return 1
  cat >"$dir/src/test/java/dev/devlab/shop/ShopTest.java" <<'JAVA' || return 1
package dev.devlab.shop;

import static org.assertj.core.api.Assertions.assertThat;

import java.net.URI;
import java.net.http.HttpClient;
import java.net.http.HttpRequest;
import java.net.http.HttpResponse;
import java.net.http.HttpResponse.BodyHandlers;
import org.junit.jupiter.api.Test;
import org.springframework.beans.factory.annotation.Value;
import org.springframework.boot.test.context.SpringBootTest;

/** Starts the whole shop with a small database in memory and asks it over HTTP. */
@SpringBootTest(webEnvironment = SpringBootTest.WebEnvironment.RANDOM_PORT)
class ShopTest {

  @Value("${local.server.port}")
  int port;

  private HttpResponse<String> get(String path) throws Exception {
    var request = HttpRequest.newBuilder(URI.create("http://localhost:" + port + path)).build();
    try (var client = HttpClient.newHttpClient()) {
      return client.send(request, BodyHandlers.ofString());
    }
  }

  @Test
  void sellsMugs() throws Exception {
    assertThat(get("/api/products").body()).contains("Coffee mug");
  }

  /** Kubernetes asks this page before it sends customers to a new pod. */
  @Test
  void getsReady() throws Exception {
    assertThat(get("/actuator/health/readiness").statusCode()).isEqualTo(200);
  }
}
JAVA
  cat >"$dir/Dockerfile" <<FILE || return 1
# Holds only Java and the shop. Build the shop first: mvn -DskipTests package
FROM $DEVLAB_CAP_JAVA
RUN useradd --system --uid 10001 --no-create-home shop
WORKDIR /app
COPY target/shop.jar /app/shop.jar
USER 10001
EXPOSE 8080
ENTRYPOINT ["java", "-jar", "/app/shop.jar"]
FILE
  printf '%s\n' '# What Maven builds' 'target/' '# A login never belongs into Git' 'kubeconfig' \
    >"$dir/.gitignore" || return 1
  cat >"$dir/README.md" <<'FILE' || return 1
# shop

The shop of Acme Tea Co.

    mvn verify                  # the tests, and the form of the code
    mvn spotless:apply          # brings the code into the right form
    mvn -DskipTests package     # builds target/shop.jar

- `Dockerfile`: the image, with target/shop.jar in it.
- `k8s/postgres.yaml`: the database. `k8s/shop.yaml`: the shop. Both get the database's user and password from
  the Secret `shop-db` (keys `username` and `password`), which is not here yet.
- `keys/`: the public age keys of those who may read what is encrypted here.
FILE
  cat >"$dir/k8s/postgres.yaml" <<'YAML' || return 1
# The database: one pod with a disk that stays when the pod goes.
apiVersion: v1
kind: Service
metadata:
  name: postgres
spec:
  clusterIP: None
  selector:
    app: postgres
  ports:
    - port: 5432
---
apiVersion: apps/v1
kind: StatefulSet
metadata:
  name: postgres
  labels:
    app: postgres
spec:
  serviceName: postgres
  replicas: 1
  selector:
    matchLabels:
      app: postgres
  template:
    metadata:
      labels:
        app: postgres
    spec:
      containers:
        - name: postgres
          image: postgres:17-alpine
          ports:
            - containerPort: 5432
          env:
            - name: POSTGRES_DB
              value: shop
            - name: POSTGRES_USER
              valueFrom: { secretKeyRef: { name: shop-db, key: username } }
            - name: POSTGRES_PASSWORD
              valueFrom: { secretKeyRef: { name: shop-db, key: password } }
          readinessProbe:
            exec:
              command: [pg_isready, -h, 127.0.0.1, -d, shop]
            periodSeconds: 3
            timeoutSeconds: 3
          resources:
            requests: { cpu: 50m, memory: 64Mi }
            limits: { memory: 256Mi }
          volumeMounts:
            - name: data
              mountPath: /var/lib/postgresql/data
  volumeClaimTemplates:
    - metadata:
        name: data
      spec:
        accessModes: [ReadWriteOnce]
        resources:
          requests:
            storage: 1Gi
YAML
  cat >"$dir/k8s/shop.yaml" <<YAML || return 1
apiVersion: apps/v1
kind: Deployment
metadata:
  name: shop
  labels:
    app: shop
spec:
  replicas: 2
  # A new pod first, then an old one goes.
  strategy:
    rollingUpdate:
      maxUnavailable: 0
      maxSurge: 1
  selector:
    matchLabels:
      app: shop
  template:
    metadata:
      labels:
        app: shop
    spec:
      terminationGracePeriodSeconds: 15
      containers:
        - name: shop
          # VERSION is no real version: your pipeline puts the commit here.
          image: ci:3000/$DEVLAB_CAP_SHOP:VERSION
          ports:
            - name: http
              containerPort: 8080
          env:
            - name: DB_URL
              value: jdbc:postgresql://postgres:5432/shop
            - name: DB_USER
              valueFrom: { secretKeyRef: { name: shop-db, key: username } }
            - name: DB_PASSWORD
              valueFrom: { secretKeyRef: { name: shop-db, key: password } }
            # The pages under /chaos break the shop on purpose, for the labs after this one.
            - name: CHAOS_ENABLED
              value: "true"
          # Ready: the shop has started and its database answers.
          readinessProbe:
            httpGet: { path: /actuator/health/readiness, port: 8080 }
            periodSeconds: 2
          livenessProbe:
            httpGet: { path: /actuator/health/liveness, port: 8080 }
            initialDelaySeconds: 60
            periodSeconds: 10
          # The load balancer needs a moment to notice that a pod goes away.
          lifecycle:
            preStop:
              sleep: { seconds: 4 }
          resources:
            requests: { cpu: 50m, memory: 256Mi }
            limits: { memory: 512Mi }
---
apiVersion: v1
kind: Service
metadata:
  name: shop
spec:
  selector:
    app: shop
  ports:
    - port: 80
      targetPort: 8080
---
apiVersion: networking.k8s.io/v1
kind: Ingress
metadata:
  name: shop
spec:
  rules:
    - host: $DEVLAB_CAP_SHOP_NAME
      http:
        paths:
          - path: /
            pathType: Prefix
            backend:
              service:
                name: shop
                port:
                  number: 80
YAML
  cat >"$dir/.github/workflows/ci.yml" <<'FILE'
name: ci

on:
  push:
    branches: [main]

jobs:
  test:
    runs-on: ubuntu-latest
    steps:
      - uses: actions/checkout@v7
      - run: mvn -B -ntp verify
FILE
}

# devlab_cap_pipeline_start: the start of 9.2, for a VM at the end of 9.1: the repository acme/shop with
# its first green run and the learner's clone ~/shop; the database's password and the pipeline's age key in
# ~/secrets; and the secret REGISTRY_TOKEN, a token of the account `pipeline`, which may only write
# packages of acme: whoever reads it can push no code, which the learner's password could. Password, keys
# and token are new at every setup.
devlab_cap_pipeline_start() {
  local dir team sha rc=0 state=$DEVLAB_CAP_SHOP_STATE
  devlab_cap_shop_settings
  rm -rf "$state" && install -d -m 700 "$state" || return 1
  (
    umask 077
    openssl rand -hex 24 | tr -d '\n' >"$state/password" && [ -s "$state/password" ] &&
      age-keygen -o "$state/pipeline.key" 2>/dev/null && age-keygen -o "$state/nodira.key" 2>/dev/null
  ) || return 1
  dir=$(mktemp -d) || return 1
  { devlab_cap_shop_files "$dir/shop" &&
    printf '# The pipeline of acme/shop. Its private half is the secret SOPS_AGE_KEY.\n%s\n' \
      "$(age-keygen -y "$state/pipeline.key")" >"$dir/shop/keys/pipeline.pub" &&
    printf '# Nodira. The private half stays on my laptop.\n%s\n' \
      "$(age-keygen -y "$state/nodira.key")" >"$dir/shop/keys/nodira.pub" &&
    devlab_hello_publish "$dir/shop" && sha=$(git -C "$dir/shop" rev-parse HEAD); } || rc=1
  rm -rf "$dir"
  [ "$rc" = 0 ] || return 1

  devlab_gitea admin user create --username pipeline --email pipeline@ci.invalid \
    --random-password --must-change-password=false >/dev/null || return 1
  team=$(devlab_gitea_api POST /orgs/acme/teams \
    '{"name":"pipeline","permission":"write","units":["repo.packages"]}' | jq -r .id) || return 1
  devlab_gitea_api PUT "/teams/$team/members/pipeline" || return 1
  devlab_gitea admin user generate-access-token --username pipeline --token-name registry \
    --scopes write:package --raw | devlab_cap_shop_secret REGISTRY_TOKEN || return 1

  # Written by the learner's own account and closed from the first moment; the values go through stdin.
  runuser -u learner -- env HOME=/home/learner bash -c \
    'umask 077; mkdir -p ~/secrets && rm -f ~/secrets/db.env && cat >~/secrets/db.env' <<FILE || return 1
# The shop's database in the cluster. For the Secret shop-db.
username=shop
password=$(cat "$state/password")
FILE
  runuser -u learner -- env HOME=/home/learner bash -c \
    'umask 077; rm -f ~/secrets/pipeline.key && cat >~/secrets/pipeline.key' <"$state/pipeline.key" || return 1

  echo "Waiting for the first run of the pipeline..."
  if [ "$(devlab_hello_run "$sha" 240 push)" != success ]; then
    echo "The first run of the pipeline of $DEVLAB_CAP_SHOP was not green." >&2
    return 1
  fi
}

# devlab_cap_pipeline_code <file>: the reference pipeline of 9.2.
devlab_cap_pipeline_code() {
  cat >"$1" <<'FILE'
name: ci

on:
  push:
    branches: [main]

jobs:
  test:
    runs-on: ubuntu-latest
    steps:
      - uses: actions/checkout@v7
      - run: mvn -B -ntp verify

  release:
    needs: test
    runs-on: ubuntu-latest
    env:
      IMAGE: ci:3000/acme/shop:${{ github.sha }}
      KUBECONFIG: ./kubeconfig
    steps:
      - uses: actions/checkout@v7
      - run: mvn -B -ntp -DskipTests package
      - run: docker build -t "$IMAGE" .
      # The gate: nothing with a HIGH or CRITICAL hole that has a fix gets into the registry.
      - run: trivy image --pkg-types os --exit-code 1 --severity HIGH,CRITICAL --ignore-unfixed "$IMAGE"
      - run: echo "$TOKEN" | docker login ci:3000 -u pipeline --password-stdin
        env:
          TOKEN: ${{ secrets.REGISTRY_TOKEN }}
      - run: docker push "$IMAGE"
      - run: install -m 600 /dev/null kubeconfig && echo "$LOGIN" > kubeconfig
        env:
          LOGIN: ${{ secrets.KUBECONFIG }}
      # The database first: the shop can't start without it.
      - run: sops decrypt k8s/secret.yaml | kubectl -n shop apply -f -
        env:
          SOPS_AGE_KEY: ${{ secrets.SOPS_AGE_KEY }}
      - run: kubectl -n shop apply -f k8s/postgres.yaml
      - run: kubectl -n shop rollout status statefulset/postgres --timeout=120s
      - run: sed "s|:VERSION|:${{ github.sha }}|" k8s/shop.yaml | kubectl -n shop apply -f -
      - run: |
          if ! kubectl -n shop rollout status deployment/shop --timeout=60s; then
            kubectl -n shop rollout undo deployment/shop
            exit 1
          fi
      # The runner is used again: no login stays on it.
      - if: always()
        run: docker logout ci:3000; rm -f kubeconfig
FILE
}

# devlab_cap_pipeline_finish: from the start to the end of 9.2, as the learner: the two secrets of the
# pipeline, the password encrypted, the pipeline above; pushed, and the shop is live.
devlab_cap_pipeline_finish() {
  local dir rc=0 sha
  devlab_cap_shop_settings
  dir=$(mktemp -d) || return 1
  { chmod 755 "$dir" && devlab_cap_pipeline_code "$dir/ci.yml"; } || return 1
  sudo -iu learner bash -s "$dir/ci.yml" "$DEVLAB_GITEA_LEARNER_PASSWORD" <<'LEARNER' || rc=1
set -euo pipefail
# As the form on the web page; the value comes from stdin.
secret() {
  jq -Rs '{data: .}' | curl -fsS -u "learner:$password" -X PUT -H 'Content-Type: application/json' \
    --data-binary @- "http://ci:3000/api/v1/repos/acme/shop/actions/secrets/$1"
}
password=$2
cd ~/shop
git switch -q main
git pull -q
secret SOPS_AGE_KEY <~/secrets/pipeline.key
# The administrator's kubeconfig, with the login of deployer in place of the administrator's. In one line (-c):
# Gitea hides a secret in its logs only where it stands exactly as it was stored.
kubectl -n shop create token deployer --duration=720h |
  jq -cR --slurpfile config <(kubectl config view --raw --minify -o json) '. as $token | $config[0]
    | .users[0].user = {token: $token} | .contexts[0].context.namespace = "shop"' | secret KUBECONFIG

if [ ! -e .sops.yaml ]; then
  cat >.sops.yaml <<YAML
creation_rules:
  - path_regex: ^k8s/.*\.yaml$
    encrypted_regex: ^(data|stringData)$
    age: $(grep '^age1' keys/pipeline.pub),$(grep '^age1' keys/nodira.pub)
YAML
fi
if ! grep -qs '^sops:' k8s/secret.yaml; then
  # The open text goes through the pipe only: never a file in the repository's folder.
  kubectl -n shop create secret generic shop-db --from-env-file="$HOME/secrets/db.env" \
    --dry-run=client -o yaml | sops encrypt --filename-override k8s/secret.yaml >k8s/secret.yaml
fi
cat "$1" >.github/workflows/ci.yml
git add .sops.yaml k8s .github
if ! git diff --cached --quiet; then
  git commit -q -m "Build, scan, push and deploy every commit"
  git push -q
fi
LEARNER
  rm -rf "$dir"
  [ "$rc" = 0 ] || return 1
  sha=$(devlab_hello_head main)
  [ -n "$sha" ] || return 1
  echo "Waiting for the pipeline to bring the shop to the cluster..."
  if [ "$(devlab_hello_run "$sha" 300 push)" != success ]; then
    echo "The pipeline of $DEVLAB_CAP_SHOP did not bring the shop to the cluster." >&2
    return 1
  fi
}

# devlab_cap_with_pipeline: for the setups of 9.3 to 9.5, after devlab_cap_reset: the end of 9.2.
devlab_cap_with_pipeline() {
  devlab_cap_with_infra && devlab_cap_pipeline_start && devlab_cap_pipeline_finish
}

# ---------------------------------------------------------------------------------------------
# The end of 9.3 ("walls"): NetworkPolicies in acme/infra, HTTPS with the learner's own CA in acme/shop.
# 9.4 and 9.5 build on it.

# devlab_cap_walls_code: the reference NetworkPolicies of 9.3 for acme/infra, on stdout.
devlab_cap_walls_code() {
  cat <<'TF'
# Who may talk to whom. First nobody, then one way at a time. A way needs two doors: out of the pod that
# asks, and into the pod that answers.

resource "kubernetes_network_policy_v1" "default_deny" {
  for_each = toset([
    kubernetes_namespace_v1.shop.metadata[0].name,
    kubernetes_namespace_v1.monitoring.metadata[0].name,
  ])
  metadata {
    name      = "default-deny"
    namespace = each.value
  }
  spec {
    pod_selector {}
    policy_types = ["Ingress", "Egress"]
  }
}

# Traefik -> shop -> database, and the shop asks the cluster's DNS for names.
resource "kubernetes_network_policy_v1" "shop" {
  metadata {
    name      = "shop"
    namespace = kubernetes_namespace_v1.shop.metadata[0].name
  }
  spec {
    pod_selector {
      match_labels = { app = "shop" }
    }
    policy_types = ["Ingress", "Egress"]

    ingress {
      from {
        namespace_selector {
          match_labels = { "kubernetes.io/metadata.name" = "kube-system" }
        }
        pod_selector {
          match_labels = { "app.kubernetes.io/name" = "traefik" }
        }
      }
      ports {
        port     = "8080"
        protocol = "TCP"
      }
    }

    egress {
      to {
        pod_selector {
          match_labels = { app = "postgres" }
        }
      }
      ports {
        port     = "5432"
        protocol = "TCP"
      }
    }

    egress {
      to {
        namespace_selector {
          match_labels = { "kubernetes.io/metadata.name" = "kube-system" }
        }
        pod_selector {
          match_labels = { "k8s-app" = "kube-dns" }
        }
      }
      ports {
        port     = "53"
        protocol = "UDP"
      }
      ports {
        port     = "53"
        protocol = "TCP"
      }
    }
  }
}

resource "kubernetes_network_policy_v1" "postgres" {
  metadata {
    name      = "postgres"
    namespace = kubernetes_namespace_v1.shop.metadata[0].name
  }
  spec {
    pod_selector {
      match_labels = { app = "postgres" }
    }
    policy_types = ["Ingress"]

    ingress {
      from {
        pod_selector {
          match_labels = { app = "shop" }
        }
      }
      ports {
        port     = "5432"
        protocol = "TCP"
      }
    }
  }
}
TF
}

# devlab_cap_walls_ingress: the reference Ingress of 9.3, on stdout. The annotation is needed: with `tls`
# alone, Traefik goes on answering on port 80 (seen in the spike).
devlab_cap_walls_ingress() {
  cat <<YAML
apiVersion: networking.k8s.io/v1
kind: Ingress
metadata:
  name: shop
  annotations:
    # Only the entrance for HTTPS, not port 80.
    traefik.ingress.kubernetes.io/router.entrypoints: websecure
spec:
  tls:
    - hosts: [$DEVLAB_CAP_SHOP_NAME]
      secretName: shop-tls
  rules:
    - host: $DEVLAB_CAP_SHOP_NAME
      http:
        paths:
          # Exact: this page only. As a Prefix, "/" would be everything, also /actuator and /chaos.
          - path: /
            pathType: Exact
            backend:
              service:
                name: shop
                port:
                  number: 80
          - path: /api
            pathType: Prefix
            backend:
              service:
                name: shop
                port:
                  number: 80
YAML
}

# devlab_cap_walls_pipeline: the pipeline of 9.2, which now brings the certificate too, on stdout.
devlab_cap_walls_pipeline() {
  local file code rc=0
  file=$(mktemp) || return 1
  devlab_cap_pipeline_code "$file" || rc=1
  code=$(sed 's#^      - run: \(sops decrypt k8s/\)secret\.yaml\( | kubectl .*\)$#      - run: |\n          \1secret.yaml\2\n          \1tls.yaml\2#' "$file") || rc=1
  rm -f "$file"
  if [ "$rc" != 0 ] || ! grep -q 'k8s/tls\.yaml' <<<"$code"; then return 1; fi
  printf '%s\n' "$code"
}

# devlab_cap_walls_finish: from the start to the end of 9.3, as the learner: the NetworkPolicies applied
# and pushed; the CA in ~/ca, the shop's certificate, its key encrypted in acme/shop, the Ingress for
# HTTPS; pushed, and the pipeline has brought it. No key is printed or in a command line.
devlab_cap_walls_finish() {
  local dir rc=0 sha
  devlab_cap_shop_settings
  dir=$(mktemp -d) || return 1
  { chmod 755 "$dir" && devlab_cap_walls_code >"$dir/network.tf" && devlab_cap_walls_ingress >"$dir/ingress.yaml" &&
    devlab_cap_walls_pipeline >"$dir/ci.yml"; } || rc=1
  if [ "$rc" = 0 ]; then
    sudo -iu learner bash -s "$dir" "$DEVLAB_CAP_SHOP_NAME" <<'LEARNER' || rc=1
set -euo pipefail
. ~/.config/infra.env
export TF_CLI_CONFIG_FILE=/etc/tofu.rc
cd ~/infra
git switch -q main
git pull -q
cat "$1/network.tf" >network.tf
tofu init -input=false -no-color >/dev/null
tofu apply -input=false -auto-approve -no-color | grep -E '^Apply complete'
git add network.tf
if ! git diff --cached --quiet; then
  git commit -q -m "Walls: nobody talks to anybody, but for the ways the shop needs"
  git push -q
fi

(
  umask 077
  mkdir -p ~/ca
  cd ~/ca
  if [ ! -e ca.crt ]; then
    # Good for names under .test only: if the key gets lost, nobody can be a bank with it.
    openssl req -x509 -newkey ec -pkeyopt ec_paramgen_curve:P-256 -noenc -days 3650 \
      -addext 'nameConstraints=critical,permitted;DNS:test' \
      -keyout ca.key -out ca.crt -subj "/CN=Acme Tea Co. CA" 2>/dev/null
  fi
  if [ ! -e shop.crt ]; then
    openssl req -newkey ec -pkeyopt ec_paramgen_curve:P-256 -noenc \
      -keyout shop.key -out shop.csr -subj "/CN=$2" 2>/dev/null
    openssl x509 -req -in shop.csr -CA ca.crt -CAkey ca.key -CAcreateserial -days 365 \
      -extfile <(printf 'subjectAltName=DNS:%s\nbasicConstraints=critical,CA:FALSE\n' "$2") -out shop.crt 2>/dev/null
  fi
)

cd ~/shop
git switch -q main
git pull -q
if ! grep -qs '^sops:' k8s/tls.yaml; then
  # Open, the key never lies in the repository, not even for a moment.
  (umask 077 && kubectl create secret tls shop-tls --cert="$HOME/ca/shop.crt" --key="$HOME/ca/shop.key" \
    --dry-run=client -o yaml >~/ca/tls.yaml)
  sops encrypt --filename-override k8s/tls.yaml ~/ca/tls.yaml >k8s/tls.yaml
  rm ~/ca/tls.yaml
fi
# The Ingress is the last part of the file, from this line on.
line=$(grep -n '^apiVersion: networking.k8s.io/v1$' k8s/shop.yaml | cut -d: -f1)
rest=$(head -n "$((line - 1))" k8s/shop.yaml)
{ printf '%s\n' "$rest"; cat "$1/ingress.yaml"; } >k8s/shop.yaml
cat "$1/ci.yml" >.github/workflows/ci.yml
git add k8s .github
if ! git diff --cached --quiet; then
  git commit -q -m "HTTPS with our own CA; only / and /api from outside"
  git push -q
fi
LEARNER
  fi
  rm -rf "$dir"
  if [ "$rc" != 0 ]; then
    echo "The walls or the certificate could not be made." >&2
    return 1
  fi
  sha=$(devlab_hello_head main)
  [ -n "$sha" ] || return 1
  echo "Waiting for the pipeline to bring HTTPS to the cluster..."
  if [ "$(devlab_hello_run "$sha" 300 push)" != success ]; then
    echo "The pipeline of $DEVLAB_CAP_SHOP did not bring HTTPS to the cluster." >&2
    return 1
  fi
}

# devlab_cap_with_walls: for the setups of 9.4 and 9.5, after devlab_cap_reset: the end of 9.3.
devlab_cap_with_walls() {
  devlab_cap_with_pipeline && devlab_cap_walls_finish
}

# ---------------------------------------------------------------------------------------------
# acme/infra: the start and the end of 9.4 ("monitoring"). 9.5 builds everything again from the end.

# devlab_cap_monitoring_files <dir>: the start of 9.4 for acme/infra: Prometheus and Alertmanager run, with
# files in monitoring/ that say almost nothing.
devlab_cap_monitoring_files() {
  local dir=$1
  install -d -m 755 "$dir/monitoring" || return 1
  cat >"$dir/monitoring.tf" <<'TF' || return 1
resource "kubernetes_namespace_v1" "monitoring" {
  metadata {
    name = "monitoring"
    labels = {
      "pod-security.kubernetes.io/enforce" = "baseline"
    }
  }
}

# Prometheus asks for the numbers, keeps them and decides whether something is wrong.
resource "kubernetes_config_map_v1" "prometheus" {
  metadata {
    name      = "prometheus"
    namespace = kubernetes_namespace_v1.monitoring.metadata[0].name
  }
  # In the pod, these files are in /etc/prometheus.
  data = {
    "prometheus.yml" = file("${path.module}/monitoring/prometheus.yml")
    "rules.yml"      = file("${path.module}/monitoring/rules.yml")
  }
}

resource "kubernetes_deployment_v1" "prometheus" {
  metadata {
    name      = "prometheus"
    namespace = kubernetes_namespace_v1.monitoring.metadata[0].name
  }
  spec {
    replicas = 1
    # Never two at once: each alert would come twice.
    strategy {
      type = "Recreate"
    }
    selector {
      match_labels = { app = "prometheus" }
    }
    template {
      metadata {
        labels = { app = "prometheus" }
        # Another configuration, another pod: Prometheus reads its files only when it starts.
        annotations = { "acme.test/config" = sha1(jsonencode(kubernetes_config_map_v1.prometheus.data)) }
      }
      spec {
        # It asks Kubernetes for nothing, so it gets no login for it.
        automount_service_account_token = false
        container {
          name  = "prometheus"
          image = "prom/prometheus:v3.13.7"
          args = [
            "--config.file=/etc/prometheus/prometheus.yml",
            "--storage.tsdb.path=/prometheus",
            "--storage.tsdb.retention.time=1d",
          ]
          port {
            container_port = 9090
          }
          readiness_probe {
            http_get {
              path = "/-/ready"
              port = 9090
            }
            period_seconds = 2
          }
          resources {
            requests = { cpu = "50m", memory = "128Mi" }
            limits   = { memory = "256Mi" }
          }
          volume_mount {
            name       = "config"
            mount_path = "/etc/prometheus"
          }
        }
        volume {
          name = "config"
          config_map {
            name = kubernetes_config_map_v1.prometheus.metadata[0].name
          }
        }
      }
    }
  }
  # With a mistake in a file, the pod never gets ready. Then tofu waits this long, not ten minutes.
  timeouts {
    create = "90s"
    update = "90s"
  }
}

resource "kubernetes_service_v1" "prometheus" {
  metadata {
    name      = "prometheus"
    namespace = kubernetes_namespace_v1.monitoring.metadata[0].name
  }
  spec {
    selector = { app = "prometheus" }
    port {
      port = 9090
    }
  }
}

# Alertmanager hears from Prometheus what is wrong, and tells the right people.
resource "kubernetes_config_map_v1" "alertmanager" {
  metadata {
    name      = "alertmanager"
    namespace = kubernetes_namespace_v1.monitoring.metadata[0].name
  }
  # In the pod, this file is in /etc/alertmanager.
  data = {
    "alertmanager.yml" = file("${path.module}/monitoring/alertmanager.yml")
  }
}

resource "kubernetes_deployment_v1" "alertmanager" {
  metadata {
    name      = "alertmanager"
    namespace = kubernetes_namespace_v1.monitoring.metadata[0].name
  }
  spec {
    replicas = 1
    strategy {
      type = "Recreate"
    }
    selector {
      match_labels = { app = "alertmanager" }
    }
    template {
      metadata {
        labels      = { app = "alertmanager" }
        annotations = { "acme.test/config" = sha1(jsonencode(kubernetes_config_map_v1.alertmanager.data)) }
      }
      spec {
        automount_service_account_token = false
        container {
          name  = "alertmanager"
          image = "prom/alertmanager:v0.35.1"
          args = [
            "--config.file=/etc/alertmanager/alertmanager.yml",
            "--storage.path=/alertmanager",
            # There is only one: it looks for no others.
            "--cluster.listen-address=",
          ]
          port {
            container_port = 9093
          }
          readiness_probe {
            http_get {
              path = "/-/ready"
              port = 9093
            }
            period_seconds = 2
          }
          resources {
            requests = { cpu = "20m", memory = "32Mi" }
            limits   = { memory = "128Mi" }
          }
          volume_mount {
            name       = "config"
            mount_path = "/etc/alertmanager"
          }
        }
        volume {
          name = "config"
          config_map {
            name = kubernetes_config_map_v1.alertmanager.metadata[0].name
          }
        }
      }
    }
  }
  timeouts {
    create = "90s"
    update = "90s"
  }
}

resource "kubernetes_service_v1" "alertmanager" {
  metadata {
    name      = "alertmanager"
    namespace = kubernetes_namespace_v1.monitoring.metadata[0].name
  }
  spec {
    selector = { app = "alertmanager" }
    port {
      port = 9093
    }
  }
}
TF
  cat >"$dir/monitoring/prometheus.yml" <<'YAML' || return 1
# Prometheus. It asks its targets every 5 seconds, and there are none yet.
global:
  scrape_interval: 5s
  evaluation_interval: 5s

rule_files:
  - /etc/prometheus/rules.yml

scrape_configs: []
YAML
  cat >"$dir/monitoring/rules.yml" <<'YAML' || return 1
# The alert rules. There are none yet.
groups: []
YAML
  cat >"$dir/monitoring/alertmanager.yml" <<'YAML' || return 1
# Alertmanager. Every alert goes to nobody.
route:
  receiver: nobody

receivers:
  - name: nobody
YAML
}

# devlab_cap_monitoring_start: the start of 9.4, for a VM at the end of 9.3: the files above applied and
# pushed, and the pager waits for a call.
devlab_cap_monitoring_start() {
  local dir rc=0
  dir=$(mktemp -d) || return 1
  { chmod 755 "$dir" && devlab_cap_monitoring_files "$dir"; } || rc=1
  if [ "$rc" = 0 ]; then
    devlab_cap_monitoring_apply "$dir" "Prometheus and Alertmanager run, but they watch nothing yet" || rc=1
  fi
  rm -rf "$dir"
  if [ "$rc" != 0 ]; then
    echo "Prometheus and Alertmanager could not be started." >&2
    return 1
  fi
  if ! systemctl enable --now pager 2>/dev/null; then
    echo "The pager did not start." >&2
    return 1
  fi
}

# devlab_cap_monitoring_apply <dir> <message>: copies the files into the learner's ~/infra, applies them, and
# pushes them with this message.
devlab_cap_monitoring_apply() {
  sudo -iu learner bash -s "$1" "$2" <<'LEARNER'
set -euo pipefail
. ~/.config/infra.env
export TF_CLI_CONFIG_FILE=/etc/tofu.rc
cd ~/infra
git switch -q main
git pull -q
cp -r "$1"/. .
tofu init -input=false -no-color >/dev/null
tofu apply -input=false -auto-approve -no-color | grep -E '^Apply complete'
git add -A
if ! git diff --cached --quiet; then
  git commit -q -m "$2"
  git push -q
fi
LEARNER
}

# devlab_cap_monitoring_code <dir>: the reference of 9.4 for acme/infra.
devlab_cap_monitoring_code() {
  local dir=$1
  install -d -m 755 "$dir/monitoring" || return 1
  cat >"$dir/monitoring/prometheus.yml" <<'YAML' || return 1
global:
  scrape_interval: 5s
  evaluation_interval: 5s

rule_files:
  - /etc/prometheus/rules.yml

alerting:
  alertmanagers:
    - static_configs:
        - targets: ["alertmanager:9093"]

scrape_configs:
  - job_name: shop
    metrics_path: /actuator/prometheus
    # The name shop-pods has one address for each pod that is ready. The Service `shop` has one for all.
    # The dot at the end: the name is complete, so nobody outside of the cluster is asked for longer ones.
    dns_sd_configs:
      - names: [shop-pods.shop.svc.cluster.local.]
        type: A
        port: 8080
        refresh_interval: 5s
YAML
  cat >"$dir/monitoring/rules.yml" <<'YAML' || return 1
groups:
  - name: shop
    rules:
      # Without a pod there is no target, and no `up` that could be 0. So: is there no `up` with a 1?
      - alert: ShopGone
        expr: absent(up{job="shop"} == 1)
        for: 15s
        labels:
          severity: page
        annotations:
          summary: No pod of the shop answers
          runbook: "kubectl -n shop get pods"
      - alert: ShopErrors
        expr: >-
          sum(rate(http_server_requests_seconds_count{job="shop",status=~"5.."}[30s]))
          / sum(rate(http_server_requests_seconds_count{job="shop"}[30s])) > 0.05
        for: 15s
        labels:
          severity: page
        annotations:
          summary: "{{ $value | humanizePercentage }} of the shop's answers are errors"
          runbook: "kubectl -n shop logs -l app=shop"
YAML
  cat >"$dir/monitoring/alertmanager.yml" <<YAML || return 1
route:
  receiver: pager
  group_by: [alertname]
  group_wait: 5s
  group_interval: 10s
  repeat_interval: 4h

receivers:
  - name: pager
    webhook_configs:
      - url: http://${DEVLAB_K8S_GATEWAY:?the address of the pager}:9095/page
        send_resolved: true
YAML
  cat >"$dir/shop-pods.tf" <<'TF' || return 1
# For Prometheus: without an address of its own, the Service's name has the addresses of all pods that are ready.
resource "kubernetes_service_v1" "shop_pods" {
  metadata {
    name      = "shop-pods"
    namespace = kubernetes_namespace_v1.shop.metadata[0].name
  }
  spec {
    cluster_ip = "None"
    selector   = { app = "shop" }
    port {
      port = 8080
    }
  }
}
TF
  cat >"$dir/network-monitoring.tf" <<TF
# The way of an alert: Prometheus asks the shop, Prometheus tells Alertmanager, Alertmanager calls the pager.

# Into the shop, for Prometheus.
resource "kubernetes_network_policy_v1" "prometheus_to_shop" {
  metadata {
    name      = "prometheus-to-shop"
    namespace = kubernetes_namespace_v1.shop.metadata[0].name
  }
  spec {
    pod_selector {
      match_labels = { app = "shop" }
    }
    policy_types = ["Ingress"]
    ingress {
      from {
        namespace_selector {
          match_labels = { "kubernetes.io/metadata.name" = "monitoring" }
        }
        pod_selector {
          match_labels = { app = "prometheus" }
        }
      }
      ports {
        port     = "8080"
        protocol = "TCP"
      }
    }
  }
}

resource "kubernetes_network_policy_v1" "prometheus" {
  metadata {
    name      = "prometheus"
    namespace = kubernetes_namespace_v1.monitoring.metadata[0].name
  }
  spec {
    pod_selector {
      match_labels = { app = "prometheus" }
    }
    policy_types = ["Egress"]

    egress {
      to {
        namespace_selector {
          match_labels = { "kubernetes.io/metadata.name" = "shop" }
        }
        pod_selector {
          match_labels = { app = "shop" }
        }
      }
      ports {
        port     = "8080"
        protocol = "TCP"
      }
    }

    egress {
      to {
        pod_selector {
          match_labels = { app = "alertmanager" }
        }
      }
      ports {
        port     = "9093"
        protocol = "TCP"
      }
    }

    egress {
      to {
        namespace_selector {
          match_labels = { "kubernetes.io/metadata.name" = "kube-system" }
        }
        pod_selector {
          match_labels = { "k8s-app" = "kube-dns" }
        }
      }
      ports {
        port     = "53"
        protocol = "UDP"
      }
      ports {
        port     = "53"
        protocol = "TCP"
      }
    }
  }
}

resource "kubernetes_network_policy_v1" "alertmanager" {
  metadata {
    name      = "alertmanager"
    namespace = kubernetes_namespace_v1.monitoring.metadata[0].name
  }
  spec {
    pod_selector {
      match_labels = { app = "alertmanager" }
    }
    policy_types = ["Ingress", "Egress"]

    ingress {
      from {
        pod_selector {
          match_labels = { app = "prometheus" }
        }
      }
      ports {
        port     = "9093"
        protocol = "TCP"
      }
    }

    # The pager is no pod, so it needs its address. Gitea has the same one, with another port.
    egress {
      to {
        ip_block {
          cidr = "$DEVLAB_K8S_GATEWAY/32"
        }
      }
      ports {
        port     = "9095"
        protocol = "TCP"
      }
    }
  }
}
TF
}

# devlab_cap_monitoring_finish: from the start to the end of 9.4, as the learner.
devlab_cap_monitoring_finish() {
  local dir rc=0
  dir=$(mktemp -d) || return 1
  { chmod 755 "$dir" && devlab_cap_monitoring_code "$dir"; } || rc=1
  if [ "$rc" = 0 ]; then
    devlab_cap_monitoring_apply "$dir" "The shop calls the pager when it is gone or answers with errors" || rc=1
  fi
  rm -rf "$dir"
  if [ "$rc" != 0 ]; then
    echo "The alerts could not be brought to the cluster." >&2
    return 1
  fi
}

# devlab_cap_with_monitoring: for the setup of 9.5, after devlab_cap_reset: the end of 9.4.
devlab_cap_with_monitoring() {
  devlab_cap_with_walls && devlab_cap_monitoring_start && devlab_cap_monitoring_finish
}

# ---------------------------------------------------------------------------------------------
# 9.5 ("rebuild"): the end of 9.4 with one way made by hand, a backup, and then a new, empty cluster.

# devlab_cap_rebuild_code <dir>: the monitoring of 9.4 for acme/infra, without the door of the shop for
# Prometheus: "somebody opened it with kubectl".
devlab_cap_rebuild_code() {
  local file=$1/network-monitoring.tf code
  devlab_cap_monitoring_files "$1" && devlab_cap_monitoring_code "$1" || return 1
  # From its comment to the next resource.
  code=$(awk '/^# Into the shop, for Prometheus\.$/ { skip = 1 }
    /^resource "kubernetes_network_policy_v1" "prometheus" \{$/ { skip = 0 } !skip' "$file") || return 1
  if grep -q prometheus_to_shop <<<"$code" || [ "$(grep -c '^resource ' <<<"$code")" != 2 ]; then return 1; fi
  printf '%s\n' "$code" >"$file"
}

# devlab_cap_rebuild_start: the start of 9.5, for a VM after devlab_cap_reset. The orders that must come back are in
# $DEVLAB_CAP_SHOP_STATE/orders.json, for root only.
devlab_cap_rebuild_start() {
  local dir rc=0
  devlab_cap_with_walls || return 1
  dir=$(mktemp -d) || return 1
  { chmod 755 "$dir" && devlab_cap_rebuild_code "$dir" &&
    devlab_cap_monitoring_apply "$dir" "Prometheus, Alertmanager, and two alerts for the pager"; } || rc=1
  rm -rf "$dir"
  if [ "$rc" != 0 ]; then
    echo "Prometheus and Alertmanager could not be started." >&2
    return 1
  fi
  devlab_cap_backup || return 1
  echo "And now the cluster is gone. Making a new, empty one (about a minute)..."
  devlab_k8s_create || return 1
  # The password of the database is in Git now, encrypted.
  rm -f /home/learner/secrets/db.env
  devlab_cap_dead_lock || return 1
  rm -f /var/lib/pager/messages
  if ! systemctl enable --now pager 2>/dev/null; then
    echo "The pager did not start." >&2
    return 1
  fi
}

# devlab_cap_backup: some orders in the shop, and "last night's" backup of the database in ~/backup. With `--clean
# --if-exists`, it can be played into an empty database and into one that the shop has filled already.
devlab_cap_backup() {
  local state=$DEVLAB_CAP_SHOP_STATE file product quantity count=0
  local -a ask=(curl -skf -m 10 --resolve "$DEVLAB_CAP_SHOP_NAME:443:127.0.0.1" -H 'Content-Type: application/json')
  local site=https://$DEVLAB_CAP_SHOP_NAME
  for _ in $(seq 60); do
    if "${ask[@]}" "$site/api/products" >/dev/null 2>&1; then break; fi
    sleep 1
  done
  # Numbers that nobody can guess, for a product that no new shop has.
  product=$("${ask[@]}" "$site/api/products" -d "{\"name\":\"Tea caddy $(shuf -i 1000-9999 -n 1)\",\"priceCents\":$(shuf -i 900-4900 -n 1),\"stock\":900}" |
    jq -er .id) || return 1
  for quantity in $(shuf -i 2-90 -n 4); do
    "${ask[@]}" "$site/api/orders" -d "{\"productId\":$product,\"quantity\":$quantity}" >/dev/null || return 1
    count=$((count + 1))
  done
  "${ask[@]}" "$site/api/orders" | jq -c '[.[] | {id, productId, quantity, totalCents}]' >"$state/orders.json" || return 1
  [ "$(jq length "$state/orders.json")" = "$count" ] || return 1
  # shellcheck disable=SC2016 # expands in the pod
  timeout 60 kubectl -n shop exec postgres-0 -- sh -c \
    'pg_dump --clean --if-exists --no-owner -U "$POSTGRES_USER" -d "$POSTGRES_DB"' >"$state/backup.sql" </dev/null || return 1
  grep -q '^-- PostgreSQL database dump complete' "$state/backup.sql" || return 1
  file=/home/learner/backup/shop-$(date -d yesterday +%F).sql
  install -d -o learner -g learner -m 700 /home/learner/backup || return 1
  install -o learner -g learner -m 600 "$state/backup.sql" "$file"
}

# devlab_cap_dead_lock: a lock on the state, as an apply leaves it whose computer has died.
devlab_cap_dead_lock() {
  local lock
  lock=$(jq -cn --arg id "$(cat /proc/sys/kernel/random/uuid)" --arg version "$DEVLAB_TOFU_VERSION" \
    --arg time "$(date -u -d 'yesterday 22:41:07' +%FT%TZ)" \
    '{ID: $id, Operation: "OperationTypeApply", Info: "", Who: "sam@sams-laptop", Version: $version, Created: $time, Path: ""}') || return 1
  if [ "$(devlab_cap_state POST /lock "$lock" | tail -n 1)" != 200 ]; then
    echo "The state could not be locked." >&2
    return 1
  fi
}

# devlab_cap_rebuild_finish: from the start to the end of 9.5, as the learner: the lock away, the missing way in the
# code, the platform, a new login for the pipeline, the shop, the backup, the runbook. Safe to run more than once.
devlab_cap_rebuild_finish() {
  local dir rc=0 sha
  devlab_cap_shop_settings
  dir=$(mktemp -d) || return 1
  { chmod 755 "$dir" && devlab_cap_monitoring_code "$dir"; } || rc=1
  if [ "$rc" = 0 ]; then
    sudo -iu learner bash -s "$dir" "$DEVLAB_GITEA_LEARNER_PASSWORD" <<'LEARNER' || rc=1
set -euo pipefail
password=$2
. ~/.config/infra.env
export TF_CLI_CONFIG_FILE=/etc/tofu.rc
cd ~/infra
git switch -q main
git pull -q
tofu init -input=false -no-color >/dev/null
# Sam's laptop is dead, so nobody works with the state any more.
lock=$({ tofu plan -input=false -no-color -lock-timeout=0s 2>&1 || true; })
id=$(sed -nE 's/^[^A-Za-z]*ID: +([0-9a-f-]{36}).*/\1/p' <<<"$lock" | head -n 1)
# Only his: a lock of somebody else may belong to a program that still works.
if [ -n "$id" ] && grep -q 'Who: *sam@sams-laptop' <<<"$lock"; then tofu force-unlock -force "$id" >/dev/null; fi
cp "$1/network-monitoring.tf" .
tofu apply -input=false -auto-approve -no-color | grep -E '^Apply complete'
git add -A
if ! git diff --cached --quiet; then
  git commit -q -m "The door of the shop for Prometheus: until now it was only in the old cluster"
  git push -q
fi

# The old login was one of the old cluster.
kubectl -n shop create token deployer --duration=720h |
  jq -cR --slurpfile config <(kubectl config view --raw --minify -o json) '. as $token | $config[0]
    | .users[0].user = {token: $token} | .contexts[0].context.namespace = "shop"' |
  jq -Rs '{data: .}' | curl -fsS -u "learner:$password" -X PUT -H 'Content-Type: application/json' \
  --data-binary @- http://ci:3000/api/v1/repos/acme/shop/actions/secrets/KUBECONFIG
cd ~/shop
git switch -q main
git pull -q
if [ "$(kubectl -n shop get deployment shop --ignore-not-found -o jsonpath='{.spec.template.spec.containers[0].image}')" != \
  "ci:3000/acme/shop:$(git rev-parse HEAD)" ]; then
  git commit -q --allow-empty -m "Deploy to the new cluster"
  git push -q
fi
LEARNER
  fi
  rm -rf "$dir"
  if [ "$rc" != 0 ]; then
    echo "The platform could not be built again." >&2
    return 1
  fi
  sha=$(devlab_hello_head main)
  [ -n "$sha" ] || return 1
  echo "Waiting for the pipeline to bring the shop to the new cluster..."
  if [ "$(devlab_hello_run "$sha" 300 push)" != success ]; then
    echo "The pipeline of $DEVLAB_CAP_SHOP did not bring the shop to the new cluster." >&2
    return 1
  fi
  sudo -iu learner bash -s <<'LEARNER' || return 1
set -euo pipefail
kubectl -n shop exec -i postgres-0 -- sh -c 'psql -q -1 -v ON_ERROR_STOP=1 -U "$POSTGRES_USER" -d "$POSTGRES_DB"' \
  <"$(ls ~/backup/shop-*.sql | tail -n 1)" >/dev/null
cat >~/runbook.md <<'TEXT'
# The cluster is gone: how to get everything back

You need: ~/.config/infra.env, ~/secrets/pipeline.key, ~/ca, last night's file of ~/backup.
Is this computer gone too? A copy of these is in the safe of the office; Nodira and Sam can open it.
The repositories and the state are in Gitea, which has a backup of its own, in another house.

1. A new, empty cluster. `kubectl get nodes` answers.
2. `cd ~/infra`, `tofu plan`. Locked? Ask the owner of the lock; if nobody works any more: `tofu force-unlock <ID>`.
   The plan wants to make everything again. That is right: the state is about the old cluster. `tofu apply`.
3. A new login for the pipeline (`kubectl -n shop create token deployer`), as the secret KUBECONFIG of acme/shop.
4. Push a commit to acme/shop. The pipeline brings the database and the shop.
5. Play the backup into the database, with psql in the pod postgres-0.
6. Test: https://shop.test, make errors in one pod, and wait for the pager.

Lost for good: the orders since the last backup.
TEXT
LEARNER
}

# ---------------------------------------------------------------------------------------------
# Check helpers for acme/infra. The learner's code runs as the learner, never as root (D78).

# The check's fresh clone. A fixed place, so the next check finds what a killed one has left there; not
# in /tmp, where everybody can prepare a folder of that name. private/ is for root only: plans, the
# state in plain text and the learner's secrets go there and are never printed.
DEVLAB_CAP_DIR=/var/cache/devlab/check-cap
DEVLAB_CAP_PRIVATE=$DEVLAB_CAP_DIR/private
# The check's own lock on the state: the cleanup removes a lock with this ID only.
DEVLAB_CAP_LOCK='{"ID":"devlab-check","Operation":"the check of the lab","Info":"","Who":"devlab","Version":"","Created":"2026-01-01T00:00:00Z","Path":""}'

# devlab_cap_infra_clone: main of acme/infra, fresh, in $DEVLAB_CAP_DIR/infra, owned by the learner; and
# its whole history in $DEVLAB_CAP_PRIVATE/history.
devlab_cap_infra_clone() {
  rm -rf "$DEVLAB_CAP_DIR" || return 1
  install -d -m 755 "$DEVLAB_CAP_DIR" || return 1
  install -d -m 700 "$DEVLAB_CAP_PRIVATE" || return 1
  devlab_gitea_git "$DEVLAB_CAP_PRIVATE" clone -q --mirror "$DEVLAB_GITEA_URL/$DEVLAB_CAP_INFRA" \
    history 2>/dev/null || return 1
  # Root copies only Git's own files; the learner's files are written by the learner.
  git clone -q --no-hardlinks --no-checkout -b main "$DEVLAB_CAP_PRIVATE/history" \
    "$DEVLAB_CAP_DIR/infra" 2>/dev/null || return 1
  chown -R learner:learner "$DEVLAB_CAP_DIR/infra" || return 1
  devlab_cap_as_learner 20 git checkout -q main 2>/dev/null
}

# devlab_cap_as_learner <seconds> <command...>: in the fresh clone, with nothing of root's environment
# and with the values of ~/.config/infra.env, as in the learner's terminal. DEVLAB_CAP_KEY=wrong: with
# other values for the variables, so also for the passphrase, and without TF_ENCRYPTION. Without the file 9
# of devlab_check_alone: a process that outlives the check would hold its lock.
devlab_cap_as_learner() {
  local seconds=$1
  shift
  # shellcheck disable=SC2016 # expands as the learner
  timeout -k 5 "$seconds" runuser -u learner -- env -i HOME=/home/learner USER=learner LOGNAME=learner \
    PATH=/usr/local/bin:/usr/bin:/bin LANG=C.UTF-8 DEVLAB_CAP_KEY="${DEVLAB_CAP_KEY:-}" bash -c '
      cd "$0" || exit 1
      set -a
      if [ -r ~/.config/infra.env ]; then . ~/.config/infra.env; fi
      # The settings of the login shell, which runuser does not read: providers only from this VM.
      TF_CLI_CONFIG_FILE=$1
      shift
      if [ "$DEVLAB_CAP_KEY" = wrong ]; then
        unset TF_ENCRYPTION
        for name in ${!TF_VAR_@}; do
          case ${!name} in [[{]*) ;; *) printf -v "$name" %s devlab-check-another-passphrase ;; esac
        done
      fi
      exec "$@"' "$DEVLAB_CAP_DIR/infra" "$DEVLAB_TOFU_RC" "$@" </dev/null 9>&-
}

# devlab_cap_stop_left: stops what runs in the check's clone: the provider of a tofu that was killed ends
# by nobody, and the tofu of a killed check would go on changing the cluster.
devlab_cap_stop_left() {
  local pid
  for pid in $(pgrep -u learner '^(tofu|terraform-provi)'); do
    case $(readlink "/proc/$pid/cwd" 2>/dev/null) in
    "$DEVLAB_CAP_DIR"/*) kill -KILL "$pid" 2>/dev/null || true ;;
    esac
  done
}

# devlab_cap_state <METHOD> <path or ""> [JSON]: Gitea's state registry as the administrator `devlab`.
# Prints the answer and, on a last line of its own, the HTTP status.
devlab_cap_state() {
  curl -s -m 20 -X "$1" -w '\n%{http_code}\n' -H 'Content-Type: application/json' ${3:+--data-binary "$3"} \
    -K <(printf 'header = "Authorization: token %s"\n' "$(cat "$DEVLAB_GITEA_STATE/token")") \
    "$DEVLAB_CAP_STATE_URL$2"
}

# devlab_cap_state_lock: takes the lock. If another run has it: 1, and prints that run's lock (JSON).
devlab_cap_state_lock() {
  local answer
  answer=$(devlab_cap_state POST /lock "$DEVLAB_CAP_LOCK")
  [ "$(tail -n 1 <<<"$answer")" != 200 ] || return 0
  head -n 1 <<<"$answer"
  return 1
}

# devlab_cap_state_unlock: gives back the check's own lock; another one stays (Gitea compares the ID).
devlab_cap_state_unlock() {
  case $(devlab_cap_state DELETE /lock "$DEVLAB_CAP_LOCK" | tail -n 1) in
  200 | 404 | 423) return 0 ;;
  *) return 1 ;;
  esac
}

# devlab_cap_state_open_versions: how many of the stored versions of the state can be read without the
# passphrase, and how many there are: "<open> <all>". Gitea keeps every version and, in a public
# organization, gives each to anybody who knows its number.
devlab_cap_state_open_versions() {
  local list page number answer open=0 all=0
  for page in $(seq 20); do
    list=$(devlab_gitea_api GET "/packages/acme?type=terraform&q=platform&limit=50&page=$page" 2>/dev/null) || return 1
    list=$(jq -r '.[]? | select(.name == "platform") | .version' <<<"$list") || return 1
    [ -n "$list" ] || break
    for number in $list; do
      answer=$(devlab_cap_state GET "/versions/$number")
      [ "$(tail -n 1 <<<"$answer")" = 200 ] || return 1
      all=$((all + 1))
      sed '$d' <<<"$answer" | jq -e '(.encrypted_data | type == "string") and (has("resources") | not)' \
        >/dev/null 2>&1 || open=$((open + 1))
    done
  done
  echo "$open $all"
}

# devlab_cap_owner <file>: who owns an object's content, "<Apply or Update> <name>", from a file with
# its JSON and managedFields. Kubernetes counts Apply and Update of one name as two owners, and
# kubernetes_manifest (Apply) refuses to change fields of somebody else.
devlab_cap_owner() {
  jq -r '[.metadata.managedFields[]? | select(.subresource == null)
    | select(.fieldsV1 | has("f:spec") or has("f:subjects") or has("f:roleRef"))]
    | (map(select(.operation == "Apply")) + . + [{operation: "Update", manager: "kubectl"}])[0]
    | "\(.operation) \(.manager)"' "$1"
}

# devlab_cap_put <file with an object's JSON and managedFields>: the object in the cluster gets this
# content, under the name of the same owner; it is made if it isn't there. No call waits without an end, and none keeps
# the lock of the walls (file 8) when the check is killed.
devlab_cap_put() {
  local how who object verb=create
  read -r how who < <(devlab_cap_owner "$1")
  object=$(jq -c 'del(.status, .metadata.managedFields, .metadata.uid, .metadata.resourceVersion,
    .metadata.creationTimestamp, .metadata.generation)' "$1") || return 1
  if [ "$how" = Apply ]; then
    timeout 20 kubectl --request-timeout=15s apply --server-side --field-manager="$who" -f - <<<"$object" >/dev/null 2>&1
    # Not a bare `return`: in an EXIT trap, that gives the status from before the trap.
    return $?
  fi
  if timeout 20 kubectl --request-timeout=15s get -f - <<<"$object" >/dev/null 2>&1; then verb=replace; fi
  timeout 20 kubectl --request-timeout=15s "$verb" --field-manager="$who" -f - <<<"$object" >/dev/null 2>&1
} 8>&-

# ---------------------------------------------------------------------------------------------
# Check helpers for 9.3 to 9.5: the pager, faults in the shop, and who reaches whom (D76-D80).
#
# A check calls devlab_check_alone, then devlab_cap_check_back (what an interrupted check has left), and
# devlab_cap_check_back again in its trap. What there is to take back stands in $DEVLAB_CAP_CHANGES before
# it is done, and goes only when it is really back. What must end without the check runs as a unit of
# systemd: it lives on when the check is killed, and it doesn't inherit the check's lock (file 9). Nor do
# the commands in these helpers (9>&-): some wait for the cluster longer than the next check for the lock.
# These units don't survive a restart of the VM. Then only the note on disk is left, and the next check
# takes back what it names: until then, a shop without pods stays without.
# A check that also pushes commits (devlab_hello_check_trap) passes that function a cleanup of its own, which
# calls devlab_hello_check_cleanup and devlab_cap_check_back: there is only one EXIT trap.
# The names are those that the READMEs fix: the namespace and the Deployment `shop`, the shop as the
# Deployment's first container, on port 8080.

DEVLAB_CAP_CHANGES=/var/lib/devlab/check-cap

# devlab_cap_check_back: takes back all that the helpers below do. Non-zero: not everything is back,
# because the cluster didn't answer; the next check tries again.
devlab_cap_check_back() {
  local rc=0
  devlab_cap_requests off
  devlab_cap_errors_off || rc=1
  devlab_cap_shop_back || rc=1
  devlab_k8s_check_cleanup
  timeout 15 kubectl delete networkpolicies -A -l "$DEVLAB_K8S_CHECK_LABEL" >/dev/null 2>&1 &&
    devlab_cap_unit_stop devlab-cap-free-end
  # An error message also means: not sure.
  [ -z "$(timeout 15 kubectl get pods,networkpolicies -A -l "$DEVLAB_K8S_CHECK_LABEL" --ignore-not-found -o name 2>&1)" ] || rc=1
  devlab_cap_outside off
  rm -f "$DEVLAB_CAP_CHANGES/new"
  return "$rc"
} 9>&-

# devlab_cap_unit <name> <systemd-run options and command...>: starts it, in the place of an older one.
devlab_cap_unit() {
  local name=$1
  shift
  devlab_cap_unit_stop "$name"
  # One that was just stopped may still be loaded for a moment: then systemd-run refuses the name.
  for _ in 1 2 3 4 5; do
    systemd-run --quiet --collect --unit="$name" --setenv=HOME=/root "$@" 2>/dev/null && return 0
    systemctl reset-failed "$name.timer" "$name.service" 2>/dev/null
    sleep 1
  done
  return 1
}
devlab_cap_unit_stop() { systemctl stop "$1.timer" "$1.service" 2>/dev/null || true; }

# devlab_cap_later <name> <seconds> <command...>: runs it after that time, up to six times until it works:
# the cluster may just not answer.
devlab_cap_later() {
  local name=$1 seconds=$2
  shift 2
  # shellcheck disable=SC2016 # expands in the unit
  devlab_cap_unit "$name" --on-active="$seconds" --timer-property=AccuracySec=1s \
    bash -c 'for try in 1 2 3 4 5 6; do timeout 15 "$@" && exit 0; sleep 5; done; exit 1' later "$@"
}

# --- The pager ---

# devlab_cap_now: the time for the helpers below.
devlab_cap_now() { date +%s.%N; }

# devlab_cap_pages <since> <firing|resolved|open>: of the alerts that began after <since>, the names of
# those that rang the pager (firing), of those that did and are over (resolved), or are not over yet
# (open); one per line. Read from the pager's file: the VM itself can't reach the pager (devlab_cap_pager).
# It goes by the time an alert began, not a message came: Alertmanager repeats old ones. Only what came to
# the address /page counts: a ticket wakes nobody. 0: there are some. 1: none. 2: the pager doesn't run, or
# its file can't be read.
devlab_cap_pages() {
  local rc
  systemctl is-active --quiet pager || return 2
  # With limits (seconds, and 1 GB of addresses): whoever breaks into Alertmanager could make the file very long.
  (ulimit -v 1000000 && exec timeout -k 2 10 python3 -I - "$1" "$2" /var/lib/pager/messages) <<'PY'
import datetime, json, os, sys
# Python ends with 1 after an error, and that would mean "none".
sys.excepthook = lambda *_: os._exit(2)
since, what = float(sys.argv[1]), sys.argv[2]
alerts = {}  # the labels of an alert, and when it began -> its messages, in order
starts = {}  # the labels of an alert -> when it began, each time
try:
    with open(sys.argv[3], encoding="utf-8", errors="replace") as lines:
        for line in lines:
            try:
                message = json.loads(line)
                if message["path"].split("?")[0].rstrip("/") != "/page":
                    continue
                for alert in message["alerts"]:
                    began = datetime.datetime.fromisoformat(alert["startsAt"]).timestamp()
                    if began > since:
                        key = (json.dumps(alert["labels"], sort_keys=True), began)
                        if key not in alerts:
                            alerts[key] = (str(alert["name"]), [])
                            starts.setdefault(key[0], []).append(began)
                        alerts[key][1].append(alert["status"])
                        # Alertmanager makes one alert of two with little time between, and tells the end only of the later one.
                        if alert["status"] == "resolved":
                            for start in starts[key[0]]:
                                if start < began:
                                    alerts[key[0], start][1].append("resolved")
            except (ValueError, KeyError, TypeError, AttributeError):
                pass  # half a line, or not from this pager
except OSError:
    sys.exit(2)
names = set()
for name, seen in alerts.values():
    if "firing" in seen and (what == "firing" or (seen[-1] == "resolved") == (what == "resolved")):
        names.add("".join(c for c in name if c.isprintable())[:60])
print("\n".join(sorted(names)))
sys.exit(0 if names else 1)
PY
  rc=$?
  if [ "$rc" -gt 1 ]; then rc=2; fi
  return "$rc"
}

# devlab_cap_page_wait <since> <firing|resolved> <seconds>: the same, but waits for the first one.
devlab_cap_page_wait() {
  local deadline=$((SECONDS + $3)) names rc
  while :; do
    names=$(devlab_cap_pages "$1" "$2")
    rc=$?
    if [ "$rc" != 1 ] || [ "$SECONDS" -ge "$deadline" ]; then break; fi
    sleep 1
  done
  [ -z "$names" ] || printf '%s\n' "$names"
  return "$rc"
} 9>&-

# devlab_cap_forgotten <pod of Alertmanager> <seconds> [alerts that fire in Prometheus, one per line]: ends all others that
# Alertmanager still has. When Prometheus starts again (every tofu apply with a new rule does that), it doesn't know any more
# what has fired, and never says that it is over. Alertmanager then keeps the alert for four more minutes, and new
# trouble of the same name makes no page. Waits until the pager has heard of the end. 1: no answer, or one may still be open.
devlab_cap_forgotten() {
  local list one start names open deadline=$((SECONDS + $2)) first="" rc=0
  local -a labels
  list=$(devlab_cap_ask monitoring "$1" 9093 "/api/v2/alerts?active=true" 15 1000000) || return 1
  list=$(jq -c --arg keep "${3:-}" '($keep | split("\n")) as $keep | [.[] | select(.labels.alertname as $name | any($keep[]; . == $name) | not)]
    | sort_by(.startsAt)[:20][]' <<<"$list") || return 1
  [ -n "$list" ] || return 0
  while IFS= read -r one; do
    if [ "$SECONDS" -ge "$deadline" ]; then return 1; fi
    start=$(jq -r .startsAt <<<"$one")
    first=${first:-$start}
    # Alertmanager takes any name for a label, amtool only these.
    if ! jq -e 'all(.labels | keys[]; test("\\A[A-Za-z_][A-Za-z0-9_]*\\z"))' <<<"$one" >/dev/null; then
      rc=1
      continue
    fi
    # In quotes: else amtool guesses where a value with spaces or commas ends, and may make a new alert instead.
    mapfile -d '' labels < <(jq -j '.labels | to_entries[] | "\(.key)=\(.value | tojson)\u0000"' <<<"$one")
    timeout 15 kubectl -n monitoring exec "$1" -- amtool --alertmanager.url=http://127.0.0.1:9093 alert add \
      --start="$start" --end="$(date -u +%Y-%m-%dT%H:%M:%SZ)" -- "${labels[@]}" </dev/null >/dev/null 2>&1 || rc=1
  done <<<"$list"
  names=$(jq -r '.labels.alertname[:60]' <<<"$list" | sort -u)
  first=$(($(date -d "$first" +%s) - 1)) || return 1
  while :; do
    # Only what has rung there and isn't over: a ticket, or an alert without send_resolved, isn't waited for longer than this.
    open=$(devlab_cap_pages "$first" open)
    if ! grep -qxFf <(printf '%s\n' "$names") <<<"$open"; then return "$rc"; fi
    if [ "$SECONDS" -ge "$deadline" ]; then return 1; fi
    sleep 1
  done
} 9>&-

# devlab_cap_quiet <seconds>: waits until every alert is over that began since the first fault of this
# check, or of the interrupted one before it. While an old alert is still ringing, a new fault makes no new
# page. 1: one is still open, or the pager doesn't run; it is not waited for a second time, because the end
# of an alert gets lost when Alertmanager starts again. It sees only alerts that have reached the pager: one
# that is still on its way may ring later, so a check looks at which alert it got.
devlab_cap_quiet() {
  local since=$DEVLAB_CAP_CHANGES/since deadline=$((SECONDS + $1)) rc
  [ -s "$since" ] || return 0
  while :; do
    devlab_cap_pages "$(cat "$since")" open >/dev/null
    rc=$?
    if [ "$rc" != 0 ] || [ "$SECONDS" -ge "$deadline" ]; then break; fi
    sleep 1
  done
  rm -f "$since"
  [ "$rc" = 1 ]
} 9>&-

# devlab_cap_change <file>: writes stdin to a file of $DEVLAB_CAP_CHANGES, whole or not at all, and notes
# the time of the first fault.
devlab_cap_change() {
  local dir=$DEVLAB_CAP_CHANGES
  install -d -m 700 "$dir" || return 1
  [ -s "$dir/since" ] || devlab_cap_now >"$dir/since" || return 1
  cat >"$dir/new" && [ -s "$dir/new" ] && mv "$dir/new" "$dir/$1" && return 0
  rm -f "$dir/new"
  return 1
}

# --- Faults in the shop ---

# devlab_cap_pod <namespace> <deployment>: its newest pod that is ready and stays. 2: there is none. 1: the
# cluster doesn't answer.
devlab_cap_pod() {
  local answer selector
  answer=$(timeout 15 kubectl -n "$1" get deployment "$2" --ignore-not-found -o json 2>/dev/null) || return 1
  [ -n "$answer" ] || return 2
  selector=$(jq -er '.spec.selector.matchLabels | to_entries | map("\(.key)=\(.value)") | join(",")' <<<"$answer") || return 2
  answer=$(timeout 15 kubectl -n "$1" get pods -l "$selector" -o json 2>/dev/null) || return 1
  jq -er '[.items[]
    | select(.metadata.deletionTimestamp == null and any(.status.conditions[]?; .type == "Ready" and .status == "True"))]
    | sort_by(.metadata.creationTimestamp) | last | .metadata.name // empty' <<<"$answer" || return 2
}

# devlab_cap_ask <namespace> <pod> <port> <path> <seconds> <bytes> [POST]: prints what a pod answers to a GET (or an empty
# POST), asked through the API server: the node goes through every wall. Only status 200 is an answer, and never more than
# so many bytes. 2: status 404, there is no such page or pod. 1: no answer, or another status.
# Not with `kubectl get --raw` or `kubectl create --raw`: they follow a redirect to any address, as root and from this VM. So
# a pod that somebody has broken into could send out what it knows, past all NetworkPolicies.
devlab_cap_ask() {
  local folder server code rc=1 parent=/run/devlab-cap-ask
  local -a method=()
  # An empty body, and no word about its type.
  if [ "${7:-GET}" = POST ]; then method=(-X POST -d "" -H "Content-Type:"); fi
  # In memory, and only for root: the administrator's key is in it for a moment. What a killed check left goes here.
  install -d -m 700 "$parent" || return 1
  find "$parent" -mindepth 1 -maxdepth 1 -mmin +5 -exec rm -rf {} + 2>/dev/null
  folder=$(mktemp -d -p "$parent") || return 1
  if timeout 10 kubectl config view --raw --minify -o json >"$folder/config" 2>/dev/null &&
    server=$(jq -er '.clusters[0].cluster.server' "$folder/config") &&
    jq -er '.clusters[0].cluster["certificate-authority-data"]' "$folder/config" | base64 -d >"$folder/ca" &&
    jq -er '.users[0].user["client-certificate-data"]' "$folder/config" | base64 -d >"$folder/cert" &&
    jq -er '.users[0].user["client-key-data"]' "$folder/config" | base64 -d >"$folder/key" &&
    code=$(curl -q -s -g --noproxy '*' --proto '=https' -m "$5" --max-filesize "$6" --cacert "$folder/ca" --cert "$folder/cert" \
      --key "$folder/key" "${method[@]}" -o "$folder/answer" -w '%{http_code}' "$server/api/v1/namespaces/$1/pods/$2:$3/proxy$4" 2>/dev/null); then
    if [ "$code" = 404 ]; then
      rc=2
    elif [ "$code" = 200 ]; then
      if [ ! -e "$folder/answer" ] || cat "$folder/answer"; then rc=0; fi
    fi
  fi
  rm -rf "$folder"
  return "$rc"
} 9>&-

# devlab_cap_shop_container <pod>: the ID of the running shop in it; nothing when the pod is gone.
# Non-zero: the cluster doesn't answer.
devlab_cap_shop_container() {
  local pod
  pod=$(timeout 15 kubectl -n shop get pod "$1" --ignore-not-found -o json 2>/dev/null) || return 1
  [ -n "$pod" ] || return 0
  jq -r '.spec.containers[0].name as $name | .status.containerStatuses[]? | select(.name == $name) | .containerID // empty' <<<"$pod"
}

# devlab_cap_chaos <pod> <path and query>: POST to the shop's /chaos in this pod. Through the API server:
# from outside, 9.3 closes that path, and the node may always reach its pods. 2: there is no such page (the
# shop runs without CHAOS_ENABLED) or no such pod. 1: no answer.
devlab_cap_chaos() { devlab_cap_ask shop "$1" 8080 "/chaos/$2" 10 100000 POST >/dev/null; }

# devlab_cap_errors_on <percent>: so many of the requests to one of the shop's pods fail. It ends with
# devlab_cap_errors_off, or by itself after four minutes: so also when a check is killed. Only this pod's
# memory knows of it. 2: there is no ready pod, or it has no /chaos. 1: the cluster doesn't answer.
devlab_cap_errors_on() {
  local pod id
  devlab_cap_errors_off || return 1
  pod=$(devlab_cap_pod shop shop) || return $?
  id=$(devlab_cap_shop_container "$pod") && [ -n "$id" ] || return 1
  devlab_cap_change errors <<<"$pod $id" || return 1
  # shellcheck disable=SC2016 # expands in the unit
  devlab_cap_later devlab-cap-errors-off 240 \
    bash -c '. /opt/devlab/lib/capstone.sh && { devlab_cap_chaos "$1" reset || [ $? = 2 ]; }' errors "$pod" || return 1
  devlab_cap_chaos "$pod" "errors?percent=$1"
} 9>&-

# devlab_cap_errors_off: ends that. Non-zero: the pod is there and doesn't answer.
devlab_cap_errors_off() {
  local state=$DEVLAB_CAP_CHANGES/errors pod id now
  if [ -s "$state" ]; then
    read -r pod id <"$state"
    now=$(devlab_cap_shop_container "$pod") || return 1
    # Gone, or started again since: then the errors are gone too.
    if [ "$now" = "$id" ]; then
      devlab_cap_chaos "$pod" reset
      [ $? != 1 ] || return 1 # 2: a shop without /chaos never had errors from here
    fi
  fi
  devlab_cap_unit_stop devlab-cap-errors-off
  rm -f "$state"
} 9>&-

# devlab_cap_requests on|off: ten customers' requests a second to the shop, over HTTPS as from outside, for
# seven minutes at most. Without them there is no share of errors. Non-zero: the shop doesn't answer.
devlab_cap_requests() {
  local -a ask=(curl -sk -m 5 -o /dev/null --resolve "$DEVLAB_CAP_SHOP_NAME:443:127.0.0.1" "https://$DEVLAB_CAP_SHOP_NAME/api/products")
  devlab_cap_unit_stop devlab-cap-requests
  [ "$1" = on ] || return 0
  "${ask[@]}" -f || return 1
  # shellcheck disable=SC2016 # expands in the unit
  devlab_cap_unit devlab-cap-requests --property=RuntimeMaxSec=420 \
    bash -c 'while :; do "$@"; sleep 0.1; done' customers "${ask[@]}"
}

# devlab_cap_shop_away: the shop shall have no pods; the last ones need some seconds to end. It ends with
# devlab_cap_shop_back, or by itself after three minutes. Non-zero: not possible, or it has none already.
devlab_cap_shop_away() {
  local state=$DEVLAB_CAP_CHANGES/deployment patch
  devlab_cap_shop_back || return 1
  timeout 15 kubectl -n shop get deployment shop --show-managed-fields -o json 2>/dev/null |
    jq -e 'select(.spec.replicas > 0)' | devlab_cap_change deployment || return 1
  # Only this Deployment, and only while it has none: a number that the learner sets meanwhile stays.
  patch=$(jq -c '[{op: "test", path: "/metadata/uid", value: .metadata.uid}, {op: "test", path: "/spec/replicas", value: 0},
    {op: "replace", path: "/spec/replicas", value: .spec.replicas}]' "$state") || return 1
  devlab_cap_later devlab-cap-shop-back 180 \
    kubectl -n shop patch deployment shop --type json --field-manager=devlab-check -p "$patch" || return 1
  patch=$(jq -c '[{op: "test", path: "/metadata/uid", value: .metadata.uid}, {op: "test", path: "/spec/replicas", value: .spec.replicas},
    {op: "replace", path: "/spec/replicas", value: 0}]' "$state") || return 1
  timeout 15 kubectl -n shop patch deployment shop --type json --field-manager=devlab-check -p "$patch" >/dev/null 2>&1
} 9>&-

# devlab_cap_shop_back: as many pods as before, and the field belongs to its owner again: otherwise the
# learner's next `kubectl apply --server-side` would end in a conflict with the check. Whoever has changed
# the number since keeps it. Non-zero: the cluster doesn't answer. It doesn't wait for the pods.
devlab_cap_shop_back() {
  local state=$DEVLAB_CAP_CHANGES/deployment live patch
  if [ -s "$state" ]; then
    for _ in 1 2 3 4 5 6 7 8 9 10; do
      patch=none
      if live=$(timeout 15 kubectl -n shop get deployment shop --ignore-not-found --show-managed-fields -o json 2>/dev/null); then
        # First the number, then its owner, in two requests: with the first one, the API server notes the check.
        patch=$(jq -c --slurpfile old "$state" '
          def field: .fieldsV1["f:spec"]["f:replicas"];
          def who: [.manager, .operation, .apiVersion, .subresource];
          $old[0] as $before
          | if .metadata.uid != $before.metadata.uid or all(.metadata.managedFields[]?; .manager != "devlab-check" or (field | not)) then empty
            else [{op: "test", path: "/metadata/resourceVersion", value: .metadata.resourceVersion},
              if .spec.replicas != $before.spec.replicas then {op: "replace", path: "/spec/replicas", value: $before.spec.replicas}
              else {op: "replace", path: "/metadata/managedFields", value: (
                reduce ($before.metadata.managedFields[]? | select(field)) as $b (
                  .metadata.managedFields | map(if .manager == "devlab-check" then del(.fieldsV1["f:spec"]["f:replicas"])
                    | if .fieldsV1["f:spec"] == {} then del(.fieldsV1["f:spec"]) else . end else . end);
                  (map(who == ($b | who)) | index(true)) as $i
                  | if $i == null then . + [$b | .fieldsV1 = {"f:spec": {"f:replicas": {}}}]
                    else .[$i].fieldsV1["f:spec"]["f:replicas"] = {} end)
                | map(select(.fieldsV1 != {})))} end] end' <<<"${live:-{\}}") || patch=none
      fi
      [ -n "$patch" ] || break
      if [ "$patch" = none ] ||
        ! timeout 15 kubectl -n shop patch deployment shop --type json --field-manager=devlab-check -p "$patch" >/dev/null 2>&1; then
        sleep 1
      fi
    done
    [ -z "$patch" ] || return 1
  fi
  devlab_cap_unit_stop devlab-cap-shop-back
  rm -f "$state"
} 9>&-

# --- The learner's walls, taken away for a moment ---

# The names of those that did not come back, one <namespace>/<name> per line.
DEVLAB_CAP_WALLS_LEFT=/var/lib/devlab/check-walls-left

# devlab_cap_policies <namespace>: the learner's NetworkPolicies there, as a list in JSON. Non-zero: no answer.
devlab_cap_policies() {
  timeout 20 kubectl --request-timeout=15s -n "$1" get networkpolicies -l "!$DEVLAB_K8S_CHECK_LABEL" --show-managed-fields -o json 2>/dev/null
} 9>&-

# devlab_cap_policies_keep <folder> <namespace>...: writes them there, before a check deletes them. For each
# namespace a folder with its uid and a file per policy. Non-zero: not all are there, so nothing may be deleted.
devlab_cap_policies_keep() {
  local folder=$1 ns list one
  shift
  rm -rf "$folder"
  for ns in "$@"; do
    install -d -m 700 "$folder" "$folder/$ns" || return 1
    timeout 20 kubectl get namespace "$ns" -o jsonpath='{.metadata.uid}' >"$folder/$ns/uid" 2>/dev/null || return 1
    [ -s "$folder/$ns/uid" ] || return 1
    list=$(devlab_cap_policies "$ns") && list=$(jq -c '.items[] | .apiVersion = "networking.k8s.io/v1" | .kind = "NetworkPolicy"' <<<"$list") || return 1
    while read -r one; do
      [ -n "$one" ] || continue
      printf '%s\n' "$one" >"$folder/$ns/$(jq -r .metadata.name <<<"$one").json" || return 1
    done <<<"$list"
  done
} 9>&-

# devlab_cap_policies_away <folder> <namespace>...: deletes them. They come back with devlab_cap_policies_back, or by
# themselves after three minutes: also when the check is killed, the walls aren't down for long.
devlab_cap_policies_away() {
  local folder=$1 ns
  shift
  touch "$folder/changed" || return 1
  # shellcheck disable=SC2016 # expands in the unit
  devlab_cap_later devlab-cap-walls-back 180 \
    bash -c '. /opt/devlab/lib/capstone.sh && devlab_cap_policies_put "$1"' back "$folder" || return 1
  for ns in "$@"; do
    timeout 30 kubectl -n "$ns" delete networkpolicies -l "!$DEVLAB_K8S_CHECK_LABEL" >/dev/null 2>&1 || return 1
  done
} 9>&-

# devlab_cap_policies_back <folder>: those that are missing are made again. Non-zero: the cluster doesn't
# answer; then the unit tries again in a minute, and so does the next check. The unit is stopped only when they
# are back: a check that is killed in here still has it.
devlab_cap_policies_back() {
  if devlab_cap_policies_put "$1"; then
    devlab_cap_unit_stop devlab-cap-walls-back
    return 0
  fi
  # shellcheck disable=SC2016 # expands in the unit
  devlab_cap_later devlab-cap-walls-back 60 \
    bash -c '. /opt/devlab/lib/capstone.sh && devlab_cap_policies_put "$1"' back "$1"
  return 1
} 9>&-

# The work itself, for the check and for the unit: one after the other, or one would delete the folder while
# the other still reads it.
devlab_cap_policies_put() {
  (
    flock -w 60 8 || exit 1
    devlab_cap_policies_put_now "$1"
  ) 8>/run/devlab-cap-walls.lock
}
devlab_cap_policies_put_now() {
  local folder=$1 place ns file name now
  # Without "changed", nothing has been touched yet.
  if [ -e "$folder/changed" ]; then
    for place in "$folder"/*/; do
      ns=$(basename "$place")
      # Only an answer counts: without one, the next try must still find what is kept here.
      now=$(timeout 20 kubectl get namespace "$ns" --ignore-not-found -o jsonpath='{.metadata.uid}{.status.phase}' 2>/dev/null) || return 1
      [ "$now" = "$(cat "$place/uid")Active" ] || continue
      now=$(devlab_cap_policies "$ns") && now=$(jq -r '.items[].metadata.name' <<<"$now") || return 1
      # One that the check didn't save: the learner has built other walls since.
      # Then the saved ones stay away, and the next check names them.
      if [ -n "$(for name in $now; do [ -e "$place/$name.json" ] || echo other; done)" ]; then
        for file in "$place"/*.json; do
          [ -e "$file" ] || continue
          name=$(basename "$file" .json)
          grep -qxF -- "$name" <<<"$now" || echo "$ns/$name" >>"$DEVLAB_CAP_WALLS_LEFT"
        done
        continue
      fi
      for file in "$place"/*.json; do
        [ -e "$file" ] || continue
        name=$(basename "$file" .json)
        if grep -qxF -- "$name" <<<"$now"; then continue; fi
        devlab_cap_put "$file" || return 1
      done
    done
  fi
  rm -rf "$folder"
}

# --- Who reaches whom ---

# devlab_cap_outside on|off: "the internet" for the probes: 203.0.113.1, in a network of its own on this
# VM. The address is reserved for documentation, so nothing real is ever asked (D63). Non-zero: it isn't
# there, also not half of it: a probe would then leave the VM.
devlab_cap_outside() {
  local ns=devlab-outside dev=devlab-out0
  # Nothing there is normal; and setup scripts, which stop at an error, come here through devlab_cap_reset.
  ip netns del "$ns" 2>/dev/null || true
  ip link del "$dev" 2>/dev/null || true
  [ "$1" = on ] || return 0
  ip netns add "$ns" && ip link add "$dev" type veth peer name eth0 netns "$ns" &&
    ip addr add 203.0.113.2/24 dev "$dev" && ip link set "$dev" up &&
    ip -n "$ns" addr add 203.0.113.1/24 dev eth0 && ip -n "$ns" link set eth0 up &&
    ip -n "$ns" route add default via 203.0.113.2 && return 0
  devlab_cap_outside off
  return 1
}

# devlab_cap_refusal <file with the errors of kubectl>: why the cluster refused it, in its own words and
# without kubectl's warnings, on one line. Nothing: it gave no answer. Not cut to the length of an INFO: who
# masks secrets in it needs them whole.
devlab_cap_refusal() { grep -v '^Warning:' "$1" | sed 's/.*forbidden: //' | tr '\n' ' ' | cut -c1-5000; }

# devlab_cap_probe_pod <namespace> <name> [label=value...]: starts the pod devlab-<name> as a place to send
# probes from and to; devlab_cap_probes waits for it. It brings no values for memory, so it takes those of
# the learner's LimitRange, and it fits also under the pod security `restricted`. It is never "ready": with
# the shop's label in `shop`, the Service would send customers to it. If the cluster refuses it: 1, and
# prints why.
devlab_cap_probe_pod() {
  local ns=$1 name=$2 errors rc=0
  shift 2
  errors=$(mktemp) || return 1
  jq -n --arg name "devlab-$name" --arg check "$DEVLAB_K8S_CHECK_LABEL" '{apiVersion: "v1", kind: "Pod",
    metadata: {name: $name, labels: ({($check): "1"} + ($ARGS.positional | map(split("=") | {(.[0]): .[1]}) | add // {}))},
    spec: {restartPolicy: "Never", activeDeadlineSeconds: 900, terminationGracePeriodSeconds: 1, automountServiceAccountToken: false,
      securityContext: {runAsNonRoot: true, runAsUser: 65534, seccompProfile: {type: "RuntimeDefault"}},
      containers: [{name: "probe", image: "alpine:3.25", command: ["sleep", "900"], readinessProbe: {exec: {command: ["false"]}, periodSeconds: 60},
        securityContext: {allowPrivilegeEscalation: false, capabilities: {drop: ["ALL"]}}}]}}' --args "$@" |
    timeout 15 kubectl -n "$ns" create -f - >/dev/null 2>"$errors" || rc=1
  if [ "$rc" != 0 ]; then devlab_cap_refusal "$errors" | cut -c1-300; fi
  rm -f "$errors"
  return "$rc"
} 9>&-

# devlab_cap_free_out <namespace>...: the check's pods with the label dev.devlab/free=1 may go everywhere out of
# these namespaces, whatever the learner's policies say. Without it, a default deny stops the probe at its own
# door, and a target that lets every pod of the namespace in looks closed. It ends with
# devlab_cap_check_back, or by itself after ten minutes.
devlab_cap_free_out() {
  local ns
  devlab_cap_later devlab-cap-free-end 600 \
    kubectl delete networkpolicies -A -l "$DEVLAB_K8S_CHECK_LABEL" || return 1
  for ns in "$@"; do
    jq -n --arg check "$DEVLAB_K8S_CHECK_LABEL" '{apiVersion: "networking.k8s.io/v1", kind: "NetworkPolicy",
      metadata: {name: "devlab-free", labels: {($check): "1"}},
      spec: {podSelector: {matchLabels: {($check): "1", "dev.devlab/free": "1"}}, policyTypes: ["Egress"], egress: [{}]}}' |
      timeout 15 kubectl -n "$ns" create -f - >/dev/null 2>&1 || return 1
  done
} 9>&-

# devlab_cap_probes <seconds> <<<"<name> <from> <to> <port> <open|blocked>" (a line for each probe): tries
# all at the same moment and prints for each "<name> open", "<name> blocked" or "<name> unknown <why>".
#   from: <namespace>/<pod>. The probe goes out from this pod's own network, whatever its image has in it.
#   to:   <namespace>/<pod>, or dns, api, api-node (the API server by its Service and by the node's
#         address), gateway (this VM, as pods see it: Gitea and the pager), outside (devlab_cap_outside).
# blocked: no answer, although the node reached the same place at the same moment. NetworkPolicies never
# stop the node, so what doesn't answer it either is broken: that is unknown, like a probe that couldn't
# run. Never take unknown for blocked. In the check's own pods and "outside", this helper listens itself.
# It waits for the check's own pods, and until a pod is 4 seconds old: before, its walls may not stand yet.
# The last word of a line is what the check expects. If something is different, it tries all again until
# <seconds> are over (a new policy needs a moment), and then it must hold twice in a row.
# 0: all as expected. 1: not. 2, or 124 when time is up: the probes couldn't run at all; then nothing is
# printed. A probe without a line in the answer is unknown too.
devlab_cap_probes() {
  local lines gateway=${DEVLAB_K8S_GATEWAY:?is empty: was k8s.sh sourced again after capstone.sh?}
  lines=$(cat)
  timeout -k 5 $(($1 + 90)) python3 -I - "$1" "$lines" "k3d-$DEVLAB_K8S_CLUSTER-server-0" \
    "$gateway" "$DEVLAB_K8S_CHECK_LABEL" 9>&- <<'PY'
import datetime, errno, glob, json, os, re, socket, subprocess, sys, threading, time

seconds, lines, node, gateway, check_label = sys.argv[1:]
probes = [line.split() for line in lines.splitlines() if line.strip()]
if not probes or any(len(p) != 5 or p[4] not in ("open", "blocked") for p in probes):
    sys.exit(2)
OUTSIDE = "/run/netns/devlab-outside"
NEEDED = {p[1] for p in probes} | {p[2] for p in probes if "/" in p[2]}
CLOSED = {errno.ECONNREFUSED, errno.ETIMEDOUT, errno.EHOSTUNREACH, errno.ENETUNREACH, errno.ECONNRESET, errno.EACCES, errno.EPERM}


class NotNow(Exception):
    """The reason why a probe can't run."""


def output(*command):
    return subprocess.run(command, stdout=subprocess.PIPE, stderr=subprocess.DEVNULL, stdin=subprocess.DEVNULL, timeout=15, check=True).stdout


def look():
    """All pods, those that the probes need first once they run."""
    until = time.monotonic() + 40
    while True:
        pods = {p["metadata"]["namespace"] + "/" + p["metadata"]["name"]: p for p in json.loads(output("kubectl", "get", "pods", "-A", "-o", "json"))["items"]}
        mine = [pods[n] for n in NEEDED if n in pods and check_label in pods[n]["metadata"].get("labels", {})]
        if all(started(p) and p["status"].get("podIP") for p in mine) or time.monotonic() > until:
            break
        time.sleep(0.5)
    young = [started(pods[n]) for n in NEEDED if n in pods and started(pods[n])]
    if young:
        time.sleep(min(4, max(0, max(young) + 4 - time.time())))
    return pods


def started(pod):
    times = [c["state"]["running"]["startedAt"] for c in pod["status"].get("containerStatuses", []) if "running" in c.get("state", {})]
    return max((datetime.datetime.fromisoformat(t).timestamp() for t in times), default=0)


def network(name, pods):
    """The network of a pod, as a file."""
    pod = pods.get(name)
    if not pod or not started(pod) or not pod["status"].get("podIP"):
        raise NotNow("the pod " + name + " doesn't run")
    if pod["spec"].get("hostNetwork"):
        raise NotNow("the pod " + name + " uses the network of the node")
    # Every process of a pod is in a control group with the pod's number in its name.
    number = re.compile("pod" + pod["metadata"]["uid"].replace("-", "[-_]"))
    for file in glob.glob("/proc/[0-9]*/cgroup"):
        try:
            with open(file) as group:
                if number.search(group.read()):
                    return os.open(os.path.dirname(file) + "/ns/net", os.O_RDONLY)
        except OSError:
            continue  # It has just ended.
    raise NotNow("no process of the pod " + name + " was found")


def address(to, port, pods):
    if to == "gateway":
        return gateway
    if to == "outside":
        if not os.path.exists(OUTSIDE):
            raise NotNow("the check's outside isn't there")
        # Else the probe would leave this VM.
        if b" dev devlab-out0 " not in output("ip", "route", "get", "203.0.113.1"):
            raise NotNow("the way to the check's outside isn't there")
        return "203.0.113.1"
    if to == "dns":
        return output("kubectl", "-n", "kube-system", "get", "service", "kube-dns", "-o", "jsonpath={.spec.clusterIP}").decode()
    if to == "api":
        return output("kubectl", "-n", "default", "get", "service", "kubernetes", "-o", "jsonpath={.spec.clusterIP}").decode()
    if to == "api-node":
        nodes = json.loads(output("kubectl", "get", "nodes", "-o", "json"))["items"]
        return next(a["address"] for a in nodes[0]["status"]["addresses"] if a["type"] == "InternalIP")
    pod = pods.get(to)
    if not pod or not pod["status"].get("podIP"):
        raise NotNow("the pod " + to + " doesn't run")
    return pod["status"]["podIP"]


def enter(net):
    """This thread goes into another network."""
    os.setns(net, os.CLONE_NEWNET)
    with open("/proc/thread-self/net/route") as routes:
        if not any(r.split()[1] == "00000000" for r in routes.readlines()[1:]):
            raise NotNow("the network has no way out yet")


def ask(net, to, ip, port, result):
    # First of all and apart: a probe that doesn't get into the other network says nothing about its walls.
    try:
        enter(net)
    except (OSError, NotNow) as reason:
        result.append(("unknown", str(reason)))
        return
    try:
        if to == "dns":
            question = b"\x12\x34\x01\x00\x00\x01\x00\x00\x00\x00\x00\x00\x0akubernetes\x07default\x03svc\x07cluster\x05local\x00\x00\x01\x00\x01"
            for attempt in (1, 2):
                with socket.socket(socket.AF_INET, socket.SOCK_DGRAM) as s:
                    s.settimeout(1.5)
                    try:
                        s.connect((ip, port))
                        s.send(question)
                        s.recv(512)
                        break
                    except OSError:
                        if attempt == 2:
                            raise
        else:
            socket.create_connection((ip, port), 3).close()
        result.append(("open", ""))
    except TimeoutError:
        result.append(("closed", ""))
    except OSError as error:
        result.append(("closed", "") if error.errno in CLOSED else ("unknown", str(error)))


def listen(net, port, sockets):
    try:
        os.setns(net, os.CLONE_NEWNET)
        s = socket.socket()
        sockets.append(s)
        s.setsockopt(socket.SOL_SOCKET, socket.SO_REUSEADDR, 1)
        s.bind(("0.0.0.0", port))
        s.listen(64)
    except OSError:
        pass  # Then the node gets no answer either.


def together(work):
    threads = [threading.Thread(target=w[0], args=w[1:], daemon=True) for w in work]
    for t in threads:
        t.start()
    for t in threads:
        t.join(8)


def one_round():
    pods, nets, sockets, answers, listeners, asked = look(), {}, [], {}, [], []
    try:
        pid = int(output("docker", "inspect", "-f", "{{.State.Pid}}", node))
        nets["node"] = os.open("/proc/%d/ns/net" % pid, os.O_RDONLY)
        places = {}
        for name, source, to, port, _ in probes:
            try:
                if source not in nets:
                    nets[source] = network(source, pods)
                if (to, port) not in places:
                    places[to, port] = (address(to, port, pods), [])
                    if to == "outside":
                        nets[to] = nets.get(to) or os.open(OUTSIDE, os.O_RDONLY)
                        listeners.append((listen, nets[to], int(port), sockets))
                    elif to in pods and check_label in pods[to]["metadata"].get("labels", {}):
                        nets[to] = nets.get(to) or network(to, pods)
                        listeners.append((listen, nets[to], int(port), sockets))
                    asked.append((ask, nets["node"], to, places[to, port][0], int(port), places[to, port][1]))
                ip, control = places[to, port]
                answers[name] = ([], control)
                asked.append((ask, nets[source], to, ip, int(port), answers[name][0]))
            except NotNow as reason:
                answers[name] = ([("unknown", str(reason))], [])
        together(listeners)
        together(asked)
    finally:
        for s in sockets:
            s.close()
        for net in nets.values():
            os.close(net)
    results = {}
    for name, (own, control) in answers.items():
        value, why = own[0] if own else ("unknown", "the probe didn't end")
        if value == "closed":
            if control and control[0][0] == "open":
                value = "blocked"
            else:
                value, why = "unknown", "it didn't answer the node either"
        results[name] = (value, why)
    return results


deadline = time.monotonic() + int(seconds)
results, before, sure = {}, True, False
while True:
    try:
        results = one_round()
    except (OSError, ValueError, KeyError, IndexError, StopIteration, subprocess.SubprocessError):
        results = {}
    good = all(results.get(p[0], ("", ""))[0] == p[4] for p in probes)
    if good and (before or sure):
        break
    if good:
        sure = True  # Once more: it was different before.
    else:
        before = sure = False
        if time.monotonic() >= deadline:
            break
    time.sleep(1)
if not results:
    sys.exit(2)
for p in probes:
    print(" ".join((p[0],) + results[p[0]]).strip())
sys.exit(0 if good else 1)
PY
}

# --- What several checks need (used by 9.5; the checks of 9.2 to 9.4 have their own copies, see the plan) ---

# devlab_cap_printable <file>: one line of the text on stdin, for an INFO: without control characters and without
# the values in the file (one per line), not too long.
devlab_cap_printable() {
  python3 -I -c '
import sys
text = sys.stdin.buffer.read(1 << 20).decode("utf-8", "replace")
try:
    with open(sys.argv[1], encoding="utf-8", errors="replace") as secrets:
        for secret in secrets.read().splitlines():
            if len(secret) > 7:
                text = text.replace(secret, "***")
except OSError:
    pass
print("".join(c if c.isprintable() else " " for c in text).strip()[:300])' "$1"
}

# devlab_cap_login_rule <commit>: only `deployer`, and Kubernetes itself (the controller that writes the number of the version
# into a Deployment), may bring the shop's image of this commit into the Deployment shop: so the API server says who the pipeline is.
# Not every login of kube-system: one that somebody made there with all rights is an administrator, too. Non-zero: the rule didn't count in time,
# which is known only once it has refused the administrator (a try that changes nothing).
devlab_cap_login_rule() {
  timeout 30 kubectl --request-timeout=15s apply -f - >/dev/null 2>&1 <<YAML || return 1
apiVersion: admissionregistration.k8s.io/v1
kind: ValidatingAdmissionPolicy
metadata:
  name: devlab-check-login
  labels: { $DEVLAB_K8S_CHECK_LABEL: "1" }
spec:
  failurePolicy: Ignore
  matchConstraints:
    namespaceSelector: { matchLabels: { kubernetes.io/metadata.name: shop } }
    resourceRules:
      - apiGroups: [apps]
        apiVersions: [v1]
        operations: [CREATE, UPDATE]
        resources: [deployments]
  variables:
    - name: user
      expression: request.userInfo.username
    - name: cluster
      expression: >-
        variables.user.startsWith('system:') && variables.user != 'system:admin'
        && (!variables.user.startsWith('system:serviceaccount:') || variables.user == 'system:serviceaccount:kube-system:deployment-controller')
        && !(has(request.userInfo.groups) && 'system:masters' in request.userInfo.groups)
  validations:
    - expression: >-
        !(object.metadata.name == 'shop' && object.spec.template.spec.containers.exists(c, has(c.image) && c.image.contains('$1')))
        || variables.user == 'system:serviceaccount:shop:deployer' || variables.cluster
      messageExpression: >-
        'devlab-check-login: ' + variables.user + ' (a rule of the check. Is no check running? Then one was interrupted: click Check, it takes the rule away)'
---
apiVersion: admissionregistration.k8s.io/v1
kind: ValidatingAdmissionPolicyBinding
metadata:
  name: devlab-check-login
  labels: { $DEVLAB_K8S_CHECK_LABEL: "1" }
spec:
  policyName: devlab-check-login
  validationActions: [Deny]
YAML
  local until=$((SECONDS + 12))
  while [ "$SECONDS" -lt "$until" ]; do
    if timeout 10 kubectl -n shop patch deployment shop --type json --dry-run=server \
      -p "[{\"op\":\"add\",\"path\":\"/spec/template/spec/containers/0/image\",\"value\":\"ci:3000/$DEVLAB_CAP_SHOP:$1\"}]" 2>&1 |
      grep -q 'devlab-check-login: '; then return 0; fi
    sleep 1
  done
  return 1
} 9>&-

# devlab_cap_login_rule_off: takes the rule away, also the one of a killed check. Non-zero: no answer.
devlab_cap_login_rule_off() {
  timeout 30 kubectl --request-timeout=15s delete validatingadmissionpolicybindings,validatingadmissionpolicies \
    -l "$DEVLAB_K8S_CHECK_LABEL" --ignore-not-found >/dev/null 2>&1
} 9>&-

# devlab_cap_login_refused <commit>: the login that the rule has refused, from the logs of this commit's runs; nothing if none was.
# Anybody can print such a line. So it is no proof for deployer, whom the rule never refuses.
devlab_cap_login_refused() {
  local run job
  for run in $(devlab_gitea_api GET "/repos/$DEVLAB_CAP_SHOP/actions/runs?head_sha=$1&limit=50" 2>/dev/null | jq -r '.workflow_runs[]?.id'); do
    for job in $(devlab_gitea_api GET "/repos/$DEVLAB_CAP_SHOP/actions/runs/$run/attempts/1/jobs" 2>/dev/null | jq -r '.jobs[]?.id'); do
      devlab_gitea_api GET "/repos/$DEVLAB_CAP_SHOP/actions/jobs/$job/logs" 2>/dev/null | head -c 20000000
    done
  done | grep -aoE 'devlab-check-login: [A-Za-z0-9:._@-]+' | cut -d' ' -f2 |
    grep -vxE '(system:serviceaccount:shop:)?deployer' | head -n 1 | cut -c1-100
}

# devlab_cap_by_hand <known> <folder>...: what is in the namespaces shop and monitoring but in no code, one per line:
# "<Kind> <name> in <namespace>". <known>: what tofu's state has, a line "<kind> <namespace or -> <name>" each; the
# folders: clones, in which YAML files and workflows name the rest. Not here: NetworkPolicies (a check deletes them, and
# looks what comes back), pods, volumes, and what Kubernetes makes itself. Non-zero: no complete answer.
devlab_cap_by_hand() {
  local list=$DEVLAB_CAP_PRIVATE/there
  # Only names and owners are kept: the answer has all Secrets, also in an annotation of `kubectl apply`.
  timeout 40 kubectl --request-timeout=20s get -A -o json \
    deployments.apps,statefulsets.apps,daemonsets.apps,jobs.batch,cronjobs.batch,services,configmaps,secrets,serviceaccounts,resourcequotas,limitranges,roles.rbac.authorization.k8s.io,rolebindings.rbac.authorization.k8s.io,ingresses.networking.k8s.io,ingressroutes.traefik.io,middlewares.traefik.io 2>/dev/null |
    jq -c '{items: [.items[] | {kind, metadata: (.metadata | {name, namespace, labels, ownerReferences})}]}' >"$list" 2>/dev/null
  [ "${PIPESTATUS[*]}" = "0 0" ] || return 1
  timeout 20 kubectl --request-timeout=15s get clusterrolebindings.rbac.authorization.k8s.io -o json >"$list.cluster" 2>/dev/null || return 1
  timeout 30 python3 -I - "$list" "$list.cluster" "$DEVLAB_K8S_CHECK_LABEL" "$@" <<'PY' 2>/dev/null
import json, os, re, sys
import yaml

listed, cluster, label, known_file = sys.argv[1:5]
known, named, words = set(), set(), ""
with open(known_file, encoding="utf-8") as file:
    for line in file:
        known.add(tuple(line.split()))


def objects(value):
    """All that looks like an object of Kubernetes, also inside a List."""
    if isinstance(value, dict):
        if isinstance(value.get("kind"), str) and isinstance(value.get("metadata"), dict):
            named.add((value["kind"].lower(), str(value["metadata"].get("name"))))
        for one in value.get("items") or []:
            objects(one)


for folder in sys.argv[5:]:
    for place, folders, files in os.walk(folder):
        if ".git" in folders:
            folders.remove(".git")
        for name in files:
            # A pipeline may call a script, or read JSON.
            if not name.endswith((".yaml", ".yml", ".sh", ".json")) or os.path.getsize(os.path.join(place, name)) > 5_000_000:
                continue
            with open(os.path.join(place, name), encoding="utf-8", errors="replace") as file:
                text = file.read()
            # What is made by a command, or by Kustomize's generators, has no object of its own: its name counts.
            if "/workflows" in place or name.endswith((".sh", ".json")) or name in ("kustomization.yaml", "kustomization.yml"):
                words += "\n" + text
                continue
            try:
                for document in yaml.safe_load_all(text):
                    objects(document)
            except yaml.YAMLError:
                words += "\n" + text  # a template: its names count as they stand there


def in_code(kind, space, name):
    # Kustomize puts a hash behind the names of ConfigMaps and Secrets.
    plain = re.sub(r"-[a-z0-9]{10}$", "", name) if kind in ("configmap", "secret") else name
    return (kind, space, name) in known or (kind, name) in named or (kind, plain) in named or \
        re.search(r"(?<![\w.-])(%s|%s)(?![\w.-])" % (re.escape(name), re.escape(plain)), words)


# What comes by itself, and the old price list of lab 9.1, which was in no code from the beginning.
ITSELF = {("configmap", "kube-root-ca.crt"), ("serviceaccount", "default"), ("configmap", "price-list")}
with open(listed, encoding="utf-8") as file:
    items = json.load(file)["items"]
for one in items:
    meta, kind = one["metadata"], one["kind"]
    space, name = meta["namespace"], meta["name"]
    if space not in ("shop", "monitoring") or meta.get("ownerReferences") or label in (meta.get("labels") or {}):
        continue
    if (kind.lower(), name) not in ITSELF and not in_code(kind.lower(), space, name):
        print("%s %s in %s" % (kind, name, space))
with open(cluster, encoding="utf-8") as file:
    items = json.load(file)["items"]

def home(who):
    """The namespace whose logins this subject means; groups of all logins count as shop."""
    name = who.get("name") or ""
    if who.get("kind") == "ServiceAccount":
        return who.get("namespace")
    parts = name.split(":")
    if parts[:2] == ["system", "serviceaccounts"]:
        return parts[2] if len(parts) > 2 else "shop"
    if parts[:2] == ["system", "serviceaccount"]:
        return parts[2] if len(parts) > 2 else None
    return "shop" if name in ("system:authenticated", "system:unauthenticated") else None


for one in items:
    # Kubernetes' own ones are for such groups too.
    if (one["metadata"].get("labels") or {}).get("kubernetes.io/bootstrapping"):
        continue
    spaces = {home(who) for who in one.get("subjects") or []} & {"shop", "monitoring"}
    if spaces and not in_code("clusterrolebinding", "-", one["metadata"]["name"]):
        print("ClusterRoleBinding %s for logins of %s" % (one["metadata"]["name"], sorted(spaces)[0]))
PY
} 9>&-

# devlab_cap_may: which of these things logins may do, asked in one request and decided by the API server, so all
# roles and groups count. On stdin, one per line: "<namespace>/<ServiceAccount> <verb> <resource[/sub]> <namespace or ->", or
# "<login> * * -" for everything. Prints those that are allowed, in words. Non-zero: not every question was answered.
devlab_cap_may() {
  local questions=$DEVLAB_CAP_PRIVATE/questions answers=$DEVLAB_CAP_PRIVATE/may
  cat >"$questions"
  jq -Rn '{apiVersion: "v1", kind: "List", items: [inputs | split(" ") as [$who, $verb, $what, $ns]
    | ($who | split("/")) as [$home, $account] | ($what | split("/")) as [$resource, $sub]
    | {apiVersion: "authorization.k8s.io/v1", kind: "SubjectAccessReview", spec: {user: "system:serviceaccount:\($home):\($account)",
        groups: ["system:serviceaccounts", "system:serviceaccounts:\($home)", "system:authenticated"],
        resourceAttributes: {verb: $verb, resource: $resource, subresource: ($sub // ""), namespace: ($ns | if . == "-" then "" else . end),
          group: ({deployments: "apps", networkpolicies: "networking.k8s.io", roles: "rbac.authorization.k8s.io", rolebindings: "rbac.authorization.k8s.io",
            clusterrolebindings: "rbac.authorization.k8s.io", "*": "*"}[$resource] // "")}}}]}' "$questions" |
    timeout 40 kubectl create -f - -o json 2>/dev/null |
    jq -r '(.items? // [.])[] | .spec.resourceAttributes as $a | "\(.status.allowed) \(.spec.user | split(":") | "\(.[3]) of \(.[2])"): "
      + (if $a.verb == "*" then "everything, everywhere" else "\($a.verb) \($a.resource)\($a.subresource // "" | if . == "" then . else "/" + . end) in "
        + ($a.namespace // "" | if . == "" then "the whole cluster" else . end) end)' >"$answers" 2>/dev/null
  sed -n 's/^true //p' "$answers"
  [ "$(grep -cE '^(true|false) ' "$answers")" = "$(wc -l <"$questions")" ]
} 9>&-
