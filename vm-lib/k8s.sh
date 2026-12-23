#!/usr/bin/env bash
# devlab Kubernetes helpers, installed at /opt/devlab/lib/k8s.sh in every VM (decisions D34-D40).
# The `k8s` VM's cloud-init (vms/k8s-cloud-init.yaml) runs devlab_k8s_provision, so Docker, k3d,
# kubectl, a local registry with every image the labs use, and a ready three-node cluster are part
# of the `clean` snapshot. Lab setups call devlab_k8s_reset.
#
# Everything comes from official sources and is checked against a pinned SHA-256 or image digest:
# k3d and k3s releases on GitHub, kubectl from dl.k8s.io, images from Docker Hub or ghcr.io. No
# credentials; devlab redistributes nothing.
# Every step returns on failure by itself, so the helpers are safe in `if` / `||` too.

# shellcheck source=/dev/null
source "$(dirname "${BASH_SOURCE[0]}")/docker.sh"
# shellcheck source=/dev/null
source "$(dirname "${BASH_SOURCE[0]}")/shop.sh"
# shellcheck source=/dev/null
source "$(dirname "${BASH_SOURCE[0]}")/apps.sh"

# Pinned versions (2026-12-15). Bump by PR, all together (D35). kubectl follows the k3s version.
DEVLAB_K3D_VERSION=5.9.0
DEVLAB_K3D_SHA256_amd64=06d8f25bc3a971c4eb29e0ff08429b180402db0f4dec838c9eac427e296800a0
DEVLAB_K3D_SHA256_arm64=03cde5cf23e6e8e67de5a039ecf26e5b85aca82fba3e5d13dadf904cd218a250
DEVLAB_K3S_VERSION=1.37.3
DEVLAB_KUBECTL_SHA256_amd64=9a1b55af2795b25dd288dbef62387db9b5530087ab918d28c6ad067f2e3cb07c
DEVLAB_KUBECTL_SHA256_arm64=da160b41491cc5c5e575d78bb665810fb900f70fad666d834094b24ec56d304f
# k3s's own images (CoreDNS, Traefik, metrics-server, ...), one archive of the k3s release.
DEVLAB_K3S_AIRGAP_SHA256_amd64=0dc2fb9892e27f19c72ef640310afa20ee418b653a0049b44dce21bafbd8a308
DEVLAB_K3S_AIRGAP_SHA256_arm64=d1f97e2557ce29a9a0260482549068d1e07e5bb9c3061bca8e72b38174087f84

DEVLAB_K3S_IMAGE="rancher/k3s:v$DEVLAB_K3S_VERSION-k3s1"
DEVLAB_K6_IMAGE=grafana/k6:2.4.0
# "<local tag> <multi-arch index digest> <source repository>..." (sources tried in order; ghcr.io
# first, since Docker Hub limits or crawls on some networks; the digest is the same on both).
DEVLAB_K8S_OTHER_IMAGES=(
  "$DEVLAB_K3S_IMAGE sha256:80bfd663457d6bab8f12c97a6023bd681ceca2a3e9de8279e995665a33a2b956 ghcr.io/k3s-io/k3s docker.io/rancher/k3s"
  "ghcr.io/k3d-io/k3d-proxy:$DEVLAB_K3D_VERSION sha256:7be40abfeb6ac9a81d0d4157a7cbf3aacc68a64a1780ca2efb160f1aea915177 ghcr.io/k3d-io/k3d-proxy"
  "ghcr.io/k3d-io/k3d-tools:$DEVLAB_K3D_VERSION sha256:c57abce697e66feeb826922718738fe186b47779312d49d4e51e6fb9b8a6f34d ghcr.io/k3d-io/k3d-tools"
  "$DEVLAB_K6_IMAGE sha256:d41bb79cd8de5a7ad619b53570e3712633e8bff0937010a5c6c57a4747e7a276 ghcr.io/grafana/k6 docker.io/grafana/k6"
)
# Docker Official Images the labs run in the cluster; digests in docker.sh (D28).
DEVLAB_K8S_LIBRARY_IMAGES=("alpine:3.25" "nginx:1.30-alpine" "postgres:17-alpine")

# Settings of another VM with a smaller cluster (gitea.sh, D44): the number of worker nodes, only
# the images in DEVLAB_K8S_LIBRARY_IMAGES (no k6, none of our own), and the host:port of a registry
# on the VM itself that the nodes may use over plain HTTP.
DEVLAB_K8S_AGENTS=2
DEVLAB_K8S_LAB_IMAGES=yes
DEVLAB_K8S_VM_REGISTRY=""
# And for the VM `cap` (capstone.sh, D69): `yes` also publishes port 443 of the cluster (Traefik's
# HTTPS) on the VM; DEVLAB_K8S_JAVA=no leaves out the Java base image of the shop image (D38), which only
# DEVLAB_K8S_LAB_IMAGES builds with.
# DEVLAB_K8S_GATEWAY: this VM's address on the nodes' network; empty: Docker takes the first of its pool.
DEVLAB_K8S_HTTPS=no
DEVLAB_K8S_GATEWAY=""
DEVLAB_K8S_JAVA=yes

DEVLAB_K8S_CLUSTER=devlab
DEVLAB_K8S_NETWORK=k3d-devlab
# The nodes' network, away from Multipass's. Every container on it keeps its address: Docker
# otherwise hands them out in start order, so each VM boot would shuffle the nodes' IPs and
# Kubernetes needs up to 3 minutes to recover from that (M8 spike). The registry's address is
# outside Docker's own pool (--ip-range); the nodes keep the ones they got first.
DEVLAB_K8S_SUBNET=172.28.0.0/16
DEVLAB_K8S_DYNAMIC=172.28.1.0/24
DEVLAB_K8S_REGISTRY_IP=172.28.0.5
# How the labs name our own images; the nodes find that name through registries.yaml. Docker on
# the VM pushes to the same registry as localhost:5000: plain HTTP is allowed for that exact name
# only, not for *.localhost.
DEVLAB_K8S_REGISTRY=registry.localhost:5000
DEVLAB_K8S_PUSH=localhost:5000
DEVLAB_K8S_ETC=/etc/devlab-k8s
DEVLAB_K8S_STATE=/var/lib/devlab/k8s
# Present while no lab has used the cluster since it was created (D36).
DEVLAB_K8S_PRISTINE=$DEVLAB_K8S_STATE/pristine
DEVLAB_K8S_CACHE=/var/cache/devlab

# Root's kubectl (setup and check) never depends on the learner's kubeconfig.
export KUBECONFIG=/root/.kube/config

# ---------------------------------------------------------------------------------------------
# Install

# devlab_k8s_fetch <url> <sha256> <dest>: downloads a file unless <dest> already has that checksum.
devlab_k8s_fetch() {
  local url=$1 sha=$2 dest=$3
  if test -f "$dest" && echo "$sha  $dest" | sha256sum -c --quiet - >/dev/null 2>&1; then
    return 0
  fi
  echo "Downloading ${url##*/}..."
  if ! curl -fsSL --proto '=https' --proto-redir '=https' --retry 3 --connect-timeout 20 \
    --speed-limit 1000 --speed-time 60 --max-time 900 -o "$dest.tmp" "$url"; then
    rm -f "$dest.tmp"
    return 1
  fi
  if ! echo "$sha  $dest.tmp" | sha256sum -c --quiet - >/dev/null 2>&1; then
    rm -f "$dest.tmp"
    echo "devlab: ${url##*/} does not match its pinned SHA-256; refusing it" >&2
    return 1
  fi
  mv "$dest.tmp" "$dest"
}

# devlab_k8s_tools: k3d and kubectl in /usr/local/bin, with bash completion.
devlab_k8s_tools() {
  local arch k3d_sha kubectl_sha
  arch=$(dpkg --print-architecture) || return 1
  case "$arch" in
  amd64) k3d_sha=$DEVLAB_K3D_SHA256_amd64 kubectl_sha=$DEVLAB_KUBECTL_SHA256_amd64 ;;
  arm64) k3d_sha=$DEVLAB_K3D_SHA256_arm64 kubectl_sha=$DEVLAB_KUBECTL_SHA256_arm64 ;;
  *)
    echo "devlab: no k3d build for $arch" >&2
    return 1
    ;;
  esac
  devlab_k8s_fetch "https://github.com/k3d-io/k3d/releases/download/v$DEVLAB_K3D_VERSION/k3d-linux-$arch" \
    "$k3d_sha" /usr/local/bin/k3d || return 1
  devlab_k8s_fetch "https://dl.k8s.io/release/v$DEVLAB_K3S_VERSION/bin/linux/$arch/kubectl" \
    "$kubectl_sha" /usr/local/bin/kubectl || return 1
  chmod 755 /usr/local/bin/k3d /usr/local/bin/kubectl || return 1
  install -d -m 755 /etc/bash_completion.d || return 1
  kubectl completion bash >/etc/bash_completion.d/kubectl || return 1
  # `k` is the alias every guide uses; completion works for it too.
  cat >/etc/profile.d/devlab-k8s.sh <<'PROFILE' || return 1
if [ -n "$BASH_VERSION" ] && [ -n "$PS1" ]; then
  alias k=kubectl
  complete -o default -F __start_kubectl k 2>/dev/null
fi
PROFILE
  # Three nodes' worth of file watchers; Ubuntu's default of 128 instances is too low for that.
  printf 'fs.inotify.max_user_instances = 1024\nfs.inotify.max_user_watches = 524288\n' \
    >/etc/sysctl.d/90-devlab-k8s.conf || return 1
  sysctl -q -p /etc/sysctl.d/90-devlab-k8s.conf
}

# ---------------------------------------------------------------------------------------------
# Images: pulled (or built) once with Docker, then pushed to the VM's own registry, which is the
# nodes' first mirror for docker.io (D37).

# devlab_k8s_registry <writable|readonly>: (re)starts the registry container. Labs get it
# read-only, so nothing a learner does changes the images.
devlab_k8s_registry() {
  local readonly=true
  if [ "$1" = writable ]; then readonly=false; fi
  if ! docker network inspect "$DEVLAB_K8S_NETWORK" >/dev/null 2>&1; then
    docker network create --subnet "$DEVLAB_K8S_SUBNET" --ip-range "$DEVLAB_K8S_DYNAMIC" \
      ${DEVLAB_K8S_GATEWAY:+--gateway "$DEVLAB_K8S_GATEWAY"} "$DEVLAB_K8S_NETWORK" >/dev/null || return 1
  fi
  docker rm -f registry >/dev/null 2>&1
  docker run -d --pull=never --name registry --restart unless-stopped \
    --network "$DEVLAB_K8S_NETWORK" --ip "$DEVLAB_K8S_REGISTRY_IP" -p 127.0.0.1:5000:5000 \
    -v devlab-registry:/var/lib/registry \
    -e "REGISTRY_STORAGE_MAINTENANCE_READONLY={\"enabled\": $readonly}" \
    registry:3 >/dev/null || return 1
  devlab_wait_http http://127.0.0.1:5000/v2/ 30
}

# devlab_k8s_push <local image> [name in the registry]: pushes this VM's platform (the others
# were never downloaded) and drops both local names, so the image isn't stored twice.
devlab_k8s_push() {
  local target="$DEVLAB_K8S_PUSH/${2:-$1}"
  docker tag "$1" "$target" || return 1
  docker push -q --platform "linux/$(dpkg --print-architecture)" "$target" >/dev/null || return 1
  docker image rm "$target" "$1" >/dev/null
}

# devlab_k8s_app_images: hello 1.0, 1.1 and the broken 1.2 (it listens on the wrong port), and
# shop 1.0, built here from released artifacts (D38).
devlab_k8s_app_images() {
  local dir rc=0
  dir=$(mktemp -d) || return 1
  devlab_k8s_build_apps "$dir" || rc=1
  rm -rf "$dir"
  return "$rc"
}

devlab_k8s_build_apps() {
  local dir=$1 version port
  devlab_fetch_go_hello "$dir/go-hello" || return 1
  devlab_fetch_shop_jar "$dir/shop.jar" || return 1
  cat >"$dir/Dockerfile.hello" <<'DOCKERFILE' || return 1
FROM scratch
ARG VERSION
ARG PORT
ENV APP_VERSION=$VERSION PORT=$PORT
COPY go-hello /go-hello
USER 65534
EXPOSE 8080
ENTRYPOINT ["/go-hello"]
DOCKERFILE
  cat >"$dir/Dockerfile.shop" <<'DOCKERFILE' || return 1
FROM eclipse-temurin:21-jre-noble
RUN useradd --system --uid 10001 --no-create-home shop
WORKDIR /app
COPY shop.jar /app/shop.jar
USER 10001
EXPOSE 8080
ENTRYPOINT ["java", "-jar", "/app/shop.jar"]
DOCKERFILE
  for version in 1.0 1.1 1.2; do
    port=8080
    if [ "$version" = 1.2 ]; then port=9999; fi
    docker build -q -f "$dir/Dockerfile.hello" --build-arg "VERSION=$version" \
      --build-arg "PORT=$port" -t "hello:$version" "$dir" >/dev/null || return 1
    devlab_k8s_push "hello:$version" || return 1
  done
  docker build -q -f "$dir/Dockerfile.shop" -t shop:1.0 "$dir" >/dev/null || return 1
  devlab_k8s_push shop:1.0
}

# devlab_k8s_pull_other [word]: the images of DEVLAB_K8S_OTHER_IMAGES (only those whose tag
# contains the word), by digest. Needs no network for images that are there.
devlab_k8s_pull_other() {
  local entry ref digest
  local -a sources
  for entry in "${DEVLAB_K8S_OTHER_IMAGES[@]}"; do
    read -r ref digest entry <<<"$entry"
    if [[ "$ref" != *"${1:-}"* ]]; then continue; fi
    read -ra sources <<<"$entry"
    devlab_docker_pull "$ref" "$digest" "${sources[@]}" || return 1
  done
}

# devlab_k8s_images: fills the registry. Afterwards Docker itself only keeps the images that k3d
# and the registry run from.
devlab_k8s_images() {
  local arch sha ref archive loaded
  local -a java=()
  if [ "$DEVLAB_K8S_JAVA" = yes ]; then java=(eclipse-temurin:21-jre-noble); fi
  arch=$(dpkg --print-architecture) || return 1
  case "$arch" in
  amd64) sha=$DEVLAB_K3S_AIRGAP_SHA256_amd64 ;;
  arm64) sha=$DEVLAB_K3S_AIRGAP_SHA256_arm64 ;;
  *) return 1 ;;
  esac
  devlab_docker_pull_all registry:3 "${java[@]}" "${DEVLAB_K8S_LIBRARY_IMAGES[@]}" ||
    return 1
  if [ "$DEVLAB_K8S_LAB_IMAGES" = yes ]; then
    devlab_k8s_pull_other || return 1
  else
    devlab_k8s_pull_other k3 || return 1
  fi
  devlab_k8s_registry writable || return 1

  install -d -m 755 "$DEVLAB_K8S_CACHE" || return 1
  archive=$DEVLAB_K8S_CACHE/k3s-airgap-images.tar.zst
  devlab_k8s_fetch \
    "https://github.com/k3s-io/k3s/releases/download/v$DEVLAB_K3S_VERSION%2Bk3s1/k3s-airgap-images-$arch.tar.zst" \
    "$sha" "$archive" || return 1
  loaded=$(docker load -i "$archive") || return 1
  rm -f "$archive"
  # Without this, a changed output of `docker load` would push nothing and the nodes would quietly
  # get the system images from Docker Hub, by tag.
  if ! grep -q '^Loaded image: ' <<<"$loaded"; then
    echo "devlab: found no images in $archive" >&2
    return 1
  fi
  while read -r ref; do
    devlab_k8s_push "${ref#docker.io/}" || return 1
  done < <(sed -n 's/^Loaded image: //p' <<<"$loaded")

  # docker.io/library/<name> is the full name of an official image.
  for ref in "${DEVLAB_K8S_LIBRARY_IMAGES[@]}"; do
    devlab_k8s_push "$ref" "library/$ref" || return 1
  done
  if [ "$DEVLAB_K8S_LAB_IMAGES" = yes ]; then
    devlab_k8s_push "$DEVLAB_K6_IMAGE" || return 1
    devlab_k8s_app_images || return 1
  fi
  for ref in "${java[@]}"; do
    docker image rm "$ref" >/dev/null || return 1
  done
  docker builder prune -a -f >/dev/null 2>&1
  devlab_k8s_registry readonly
}

# ---------------------------------------------------------------------------------------------
# Cluster

# devlab_k8s_config: what the cluster reads at creation: the registry mirror (D37) and Traefik
# with its Gateway API provider on (D39). Traefik's chart then creates the GatewayClass "traefik"
# and the Gateway "traefik-gateway" in kube-system, here open to routes from every namespace.
devlab_k8s_config() {
  local gateway
  install -d -m 755 "$DEVLAB_K8S_ETC" || return 1
  cat >"$DEVLAB_K8S_ETC/registries.yaml" <<REGISTRIES || return 1
mirrors:
  docker.io:
    endpoint: ["http://registry:5000"]
  "$DEVLAB_K8S_REGISTRY":
    endpoint: ["http://registry:5000"]
REGISTRIES
  if [ -n "$DEVLAB_K8S_VM_REGISTRY" ]; then
    # From a node, the VM is the gateway of the Docker network.
    gateway=$(docker network inspect -f '{{(index .IPAM.Config 0).Gateway}}' "$DEVLAB_K8S_NETWORK") || return 1
    printf '  "%s":\n    endpoint: ["http://%s:%s"]\n' "$DEVLAB_K8S_VM_REGISTRY" "$gateway" \
      "${DEVLAB_K8S_VM_REGISTRY##*:}" >>"$DEVLAB_K8S_ETC/registries.yaml" || return 1
  fi
  cat >"$DEVLAB_K8S_ETC/traefik.yaml" <<'TRAEFIK' || return 1
apiVersion: helm.cattle.io/v1
kind: HelmChartConfig
metadata:
  name: traefik
  namespace: kube-system
spec:
  valuesContent: |-
    providers:
      kubernetesGateway:
        enabled: true
    gateway:
      listeners:
        web:
          port: 8000
          protocol: HTTP
          namespacePolicy:
            from: All
TRAEFIK
}

# devlab_k8s_kubeconfig: cluster-admin for root and for the learner, each in their own file.
devlab_k8s_kubeconfig() {
  install -d -m 700 /root/.kube || return 1
  (umask 077 && k3d kubeconfig get "$DEVLAB_K8S_CLUSTER" >/root/.kube/config) || return 1
  if id learner >/dev/null 2>&1; then
    install -d -o learner -g learner -m 700 /home/learner/.kube || return 1
    install -o learner -g learner -m 600 /root/.kube/config /home/learner/.kube/config || return 1
  fi
}

# devlab_k8s_pin_addresses: makes the addresses the cluster's containers got at creation permanent
# (k3d can't do that on an existing network). Stopped meanwhile, so k3s never sees them change.
devlab_k8s_pin_addresses() {
  local name ip i
  local -a names ips=()
  names=("k3d-$DEVLAB_K8S_CLUSTER-server-0" "k3d-$DEVLAB_K8S_CLUSTER-serverlb")
  for ((i = 0; i < DEVLAB_K8S_AGENTS; i++)); do names+=("k3d-$DEVLAB_K8S_CLUSTER-agent-$i"); done
  for name in "${names[@]}"; do
    ip=$(devlab_container_ip "$name" "$DEVLAB_K8S_NETWORK") || return 1
    ips+=("$ip")
  done
  docker stop -t 20 "${names[@]}" >/dev/null || return 1
  for i in "${!names[@]}"; do
    docker network disconnect "$DEVLAB_K8S_NETWORK" "${names[$i]}" || return 1
    docker network connect --ip "${ips[$i]}" "$DEVLAB_K8S_NETWORK" "${names[$i]}" || return 1
  done
  docker start "${names[@]}" >/dev/null
}

# devlab_k8s_create: deletes the cluster if there is one, creates it again and waits for it.
devlab_k8s_create() {
  local -a https=()
  if [ "$DEVLAB_K8S_HTTPS" = yes ]; then https=(--port 443:443@loadbalancer); fi
  k3d cluster delete "$DEVLAB_K8S_CLUSTER" >/dev/null 2>&1
  devlab_k8s_registry readonly || return 1
  # k3d pulls what is missing by tag, for example after `docker image prune -a`; so make sure that
  # its images (rancher/k3s, k3d-proxy, k3d-tools) are there with their digests first.
  devlab_k8s_pull_other k3 || return 1
  devlab_k8s_config || return 1
  k3d cluster create "$DEVLAB_K8S_CLUSTER" \
    --image "$DEVLAB_K3S_IMAGE" --servers 1 --agents "$DEVLAB_K8S_AGENTS" \
    --network "$DEVLAB_K8S_NETWORK" --api-port 127.0.0.1:6443 --port 80:80@loadbalancer "${https[@]}" \
    --registry-config "$DEVLAB_K8S_ETC/registries.yaml" \
    --volume "$DEVLAB_K8S_ETC/traefik.yaml:/var/lib/rancher/k3s/server/manifests/devlab-traefik.yaml@server:0" \
    --kubeconfig-update-default=false --wait --timeout 300s >/dev/null || return 1
  devlab_k8s_kubeconfig || return 1
  devlab_k8s_pin_addresses || return 1
  devlab_k8s_wait 300
}

# devlab_k8s_ready: all nodes, DNS, metrics, storage, Traefik and its Gateway work, and the
# VM's port 80 reaches Traefik (any HTTP answer: 404 as long as nothing is routed).
devlab_k8s_ready() {
  local nodes code
  nodes=$(kubectl get nodes -o json 2>/dev/null |
    jq '[.items[] | select(any(.status.conditions[]; .type == "Ready" and .status == "True"))] | length')
  [ "$nodes" = $((DEVLAB_K8S_AGENTS + 1)) ] || return 1
  kubectl -n kube-system wait --for=condition=Available --timeout=1s deploy/coredns \
    deploy/metrics-server deploy/traefik deploy/local-path-provisioner >/dev/null 2>&1 || return 1
  kubectl wait --for=condition=Available --timeout=1s apiservice/v1beta1.metrics.k8s.io \
    >/dev/null 2>&1 || return 1
  kubectl -n kube-system wait --for=condition=Programmed --timeout=1s gateway/traefik-gateway \
    >/dev/null 2>&1 || return 1
  code=$(curl -s -m 3 -o /dev/null -w '%{http_code}' http://127.0.0.1/)
  [ -n "$code" ] && [ "$code" != 000 ]
}

# devlab_k8s_wait <seconds>: until devlab_k8s_ready; shows the cluster's state when time is up.
devlab_k8s_wait() {
  local deadline=$((SECONDS + ${1:-180}))
  until devlab_k8s_ready; do
    if [ "$SECONDS" -ge "$deadline" ]; then
      echo "devlab: the cluster is not ready:" >&2
      kubectl get nodes >&2
      kubectl get pods,gateways -A >&2
      return 1
    fi
    sleep 2
  done
}

# devlab_k8s_provision: everything, once, from cloud-init.
devlab_k8s_provision() {
  devlab_docker_install || return 1
  devlab_k8s_tools || return 1
  devlab_k8s_images || return 1
  devlab_k8s_create || return 1
  install -d -m 700 "$DEVLAB_K8S_STATE" || return 1
  touch "$DEVLAB_K8S_PRISTINE" || return 1
  echo "devlab: cluster $DEVLAB_K8S_CLUSTER ready"
}

# devlab_k8s_fresh: the untouched cluster from `clean` as it is; after a lab has used it, it is
# created again (D36).
devlab_k8s_fresh() {
  if [ -e "$DEVLAB_K8S_PRISTINE" ]; then
    rm -f "$DEVLAB_K8S_PRISTINE" || return 1
    echo "Waiting for the cluster..."
    if ! devlab_k8s_wait 240; then
      echo "Creating the cluster again (about a minute)..."
      devlab_k8s_create || return 1
    fi
  else
    echo "Creating a clean cluster (about a minute)..."
    devlab_k8s_create || return 1
  fi
}

# devlab_k8s_reset: for setup scripts: devlab_k8s_fresh. Also empties the learner's ~/k8s and
# ~/answers, and removes ~/practice (the files for a tutorial).
devlab_k8s_reset() {
  devlab_k8s_fresh || return 1
  rm -rf /home/learner/k8s /home/learner/answers /home/learner/practice
  install -d -o learner -g learner -m 755 /home/learner/k8s /home/learner/answers
}

# ---------------------------------------------------------------------------------------------
# Check helpers (D40). A check script starts with
#   source /opt/devlab/lib/check.sh; source /opt/devlab/lib/k8s.sh; devlab_k8s_check_trap
# Everything a check creates carries this label, so devlab_k8s_check_cleanup finds it.
export DEVLAB_K8S_CHECK_LABEL=dev.devlab/check

# devlab_k8s_check_cleanup: removes what checks created, in every namespace, and waits until it
# is gone.
devlab_k8s_check_cleanup() {
  kubectl delete pods,jobs,configmaps -A -l "$DEVLAB_K8S_CHECK_LABEL" --ignore-not-found \
    --grace-period=1 --timeout=60s >/dev/null 2>&1
  return 0
}

# devlab_k8s_check_trap: cleans up after an earlier, interrupted check, and again when this check
# exits. It replaces any EXIT trap set before it.
devlab_k8s_check_trap() {
  devlab_k8s_check_cleanup
  trap devlab_k8s_check_cleanup EXIT
}

# devlab_k8s_client [namespace]: starts a small pod to send requests from, as another app in the
# cluster would, and prints its name. Use: kubectl exec "$pod" -- wget -qO- -T 3 http://service/
devlab_k8s_client() {
  local ns=${1:-default} name
  name=$(devlab_check_name client)
  kubectl -n "$ns" run "$name" --image=alpine:3.25 --restart=Never \
    --labels="$DEVLAB_K8S_CHECK_LABEL=1" --command -- sleep 600 >/dev/null 2>&1 || return 1
  kubectl -n "$ns" wait --for=condition=Ready "pod/$name" --timeout=60s >/dev/null 2>&1 || return 1
  printf '%s\n' "$name"
}

# devlab_k8s_requests_start <client pod> <url>: the client pod asks for the URL all the time.
# devlab_k8s_requests_stop <client pod>: stops it and prints "<answered> <failed>".
devlab_k8s_requests_start() {
  # shellcheck disable=SC2016 # expands in the pod
  kubectl -n default exec "$1" -- sh -c '
    rm -f /tmp/stop /tmp/done
    (while [ ! -e /tmp/stop ]; do
      if wget -q -O /dev/null -T 3 "$0"; then echo ok; else echo failed; fi
      sleep 0.05
    done >/tmp/requests 2>/dev/null; touch /tmp/done) >/dev/null 2>&1 &' "$2" >/dev/null 2>&1
}

devlab_k8s_requests_stop() {
  # shellcheck disable=SC2016 # expands in the pod
  kubectl -n default exec "$1" -- sh -c '
    touch /tmp/stop
    for _ in 1 2 3 4 5 6 7 8 9 10; do [ -e /tmp/done ] && break; sleep 0.5; done
    echo "$(grep -c ok /tmp/requests) $(grep -c failed /tmp/requests)"' 2>/dev/null
}

# devlab_k8s_roll <deployment> <seconds per rollout>: replaces all its pods, then goes back to
# exactly the same pod template. The marker is always the same, so checking often doesn't fill the
# rollout history (Kubernetes keeps 10 old ReplicaSets) the way `rollout restart` would.
devlab_k8s_roll() {
  local value rc=0
  for value in '"1"' null; do
    kubectl -n default patch deployment "$1" --type merge \
      -p "{\"spec\":{\"template\":{\"metadata\":{\"annotations\":{\"$DEVLAB_K8S_CHECK_LABEL-roll\":$value}}}}}" \
      >/dev/null 2>&1 || rc=1
    kubectl -n default rollout status "deployment/$1" --timeout="${2}s" >/dev/null 2>&1 || rc=1
  done
  return "$rc"
}

# devlab_k8s_learner_files <folder> <file...>: copies files of the lab's files/ (setup runs next to
# it) into ~/<folder> of the learner.
devlab_k8s_learner_files() {
  local folder=/home/learner/$1 file
  shift
  install -d -o learner -g learner -m 755 "$folder" || return 1
  for file in "$@"; do
    install -o learner -g learner -m 644 "files/$file" "$folder/" || return 1
  done
}

# devlab_k8s_answers <namespace> <app label> <port> <path> <seconds>: waits until every pod with
# the label app=<app label> answers GET <path> with success. Asks through the API server, so it
# needs no client pod and works before a Service exists.
devlab_k8s_answers() {
  local deadline=$((SECONDS + $5)) pods pod all
  while :; do
    all=yes
    pods=$(kubectl -n "$1" get pods -l "app=$2" -o name 2>/dev/null)
    [ -n "$pods" ] || all=no
    for pod in $pods; do
      kubectl get --raw "/api/v1/namespaces/$1/pods/${pod#pod/}:$3/proxy$4" >/dev/null 2>&1 || all=no
    done
    if [ "$all" = yes ]; then return 0; fi
    if [ "$SECONDS" -ge "$deadline" ]; then
      echo "devlab: the pods of $2 don't answer:" >&2
      kubectl -n "$1" get pods >&2
      return 1
    fi
    sleep 2
  done
}

# devlab_k8s_pod_pid <pod> <process name>: that pod's process, as the VM sees it. A container's
# HOSTNAME is the name of its pod.
devlab_k8s_pod_pid() {
  local pid
  for pid in $(pgrep -x "$2"); do
    if tr '\0' '\n' <"/proc/$pid/environ" 2>/dev/null | grep -qx "HOSTNAME=$1"; then
      echo "$pid"
      return 0
    fi
  done
  return 1
}
