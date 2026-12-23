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

# Settings of the helpers above for this VM.
# shellcheck disable=SC2034 # k8s.sh, gitea.sh and sec.sh read them
{
  DEVLAB_CI_GO=no
  DEVLAB_CI_CLUSTER=fresh
  DEVLAB_K8S_LIBRARY_IMAGES=("alpine:3.25" "postgres:17-alpine")
  DEVLAB_K8S_HTTPS=yes
  DEVLAB_K8S_KEEP_JAVA=yes
  DEVLAB_SEC_MAVEN_TESTS=yes
}

# Prometheus and Alertmanager for the cluster (D76), the versions of mon.sh, by multi-arch index digest
# (2026-12-23, the digest that Docker Hub's registry gives for the tag). Docker Hub first, then Google's
# public mirror of it, as D67. "<tag> <digest> <source>..."
DEVLAB_CAP_IMAGES=(
  "prom/prometheus:v3.13.7 sha256:51c6c8c4b7866c76507995b1a16559e32ea8e96a75f77aba60d681ff40a973b9 docker.io/prom/prometheus mirror.gcr.io/prom/prometheus"
  "prom/alertmanager:v0.35.1 sha256:4e3d029e69c7f61dd53a2b31a3dc427a2b81736cffca185c0854075e07969e36 docker.io/prom/alertmanager mirror.gcr.io/prom/alertmanager"
)
# The shop's name for people (D77): the cluster's port 443 (and 80) on this VM.
DEVLAB_CAP_SHOP_NAME=shop.test
# Where the pager listens: this VM on the nodes' Docker network. Pods reach it, nobody outside the VM.
DEVLAB_CAP_GATEWAY=${DEVLAB_K8S_SUBNET%.0.0/16}.0.1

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

# devlab_cap_images: Prometheus and Alertmanager into the cluster's registry, and their test programs
# (promtool, amtool) onto the VM.
devlab_cap_images() {
  local entry ref digest container rc=0
  local -a sources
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

# devlab_cap_tools: Module 8's tools (Trivy with its database, SOPS, age, gitleaks). As on `ci` (D65),
# a failed download doesn't fail the first boot: devlab_cap_reset gets what is missing.
devlab_cap_tools() {
  if ! devlab_sectools_install || ! devlab_sectools_selftest; then
    echo "devlab: WARNING: the scan and secret tools are not complete on this VM; the Start of a lab" \
      "downloads what is missing (about 0.3 GB each time)." >&2
  fi
}

# devlab_cap_pager: the pager of 7.6 on DEVLAB_CAP_GATEWAY, stopped and with no messages.
devlab_cap_pager() {
  systemctl disable --now pager >/dev/null 2>&1 || true
  rm -rf /var/lib/pager /etc/systemd/system/pager.service.d
  devlab_mon_pager_service || return 1
  install -d -m 755 /etc/systemd/system/pager.service.d || return 1
  # The address exists once Docker has made the nodes' network: until then, try again.
  cat >/etc/systemd/system/pager.service.d/devlab-cap.conf <<UNIT || return 1
[Unit]
After=docker.service
StartLimitIntervalSec=0

[Service]
Environment=PAGER_ADDRESS=$DEVLAB_CAP_GATEWAY
UNIT
  systemctl daemon-reload
}

# devlab_cap_packages: Java, Maven and openssl.
devlab_cap_packages() {
  devlab_apt_install --no-upgrade openjdk-21-jdk-headless maven openssl
}

# devlab_cap_provision: everything, once, from cloud-init.
devlab_cap_provision() {
  grep -qE "[[:space:]]$DEVLAB_CAP_SHOP_NAME\$" /etc/hosts ||
    echo "127.0.0.1 $DEVLAB_CAP_SHOP_NAME" >>/etc/hosts
  devlab_cap_step "Gitea, its runner and the cluster" devlab_ci_provision || return 1
  devlab_cap_step "Prometheus and Alertmanager" devlab_cap_images || return 1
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
  devlab_ci_reset || return 1
  devlab_sectools_ci || return 1
  devlab_tofu_install || return 1
  devlab_sec_maven_repo gitea-runner || return 1
  devlab_sec_maven_repo learner || return 1
  devlab_cap_pager || return 1
  rm -rf /home/learner/infra /home/learner/shop /home/learner/secrets /home/learner/backup \
    /home/learner/runbook.md /home/learner/.terraform.d /home/learner/.config/sops \
    /home/learner/.config/opentofu
}
