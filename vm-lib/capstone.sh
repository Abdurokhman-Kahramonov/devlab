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
  # A learner may have stopped it, and nothing below works without it.
  systemctl start docker || return 1
  devlab_ci_reset || return 1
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
    "${DEVLAB_CAP_DIR:?}"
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
# content, under the name of the same owner; it is made if it isn't there.
devlab_cap_put() {
  local how who object verb=create
  read -r how who < <(devlab_cap_owner "$1")
  object=$(jq -c 'del(.status, .metadata.managedFields, .metadata.uid, .metadata.resourceVersion,
    .metadata.creationTimestamp, .metadata.generation)' "$1") || return 1
  if [ "$how" = Apply ]; then
    kubectl apply --server-side --field-manager="$who" -f - <<<"$object" >/dev/null 2>&1
    return
  fi
  if kubectl get -f - <<<"$object" >/dev/null 2>&1; then verb=replace; fi
  kubectl "$verb" --field-manager="$who" -f - <<<"$object" >/dev/null 2>&1
}
