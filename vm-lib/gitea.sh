#!/usr/bin/env bash
# devlab helpers for the `ci` VM (Module 5), installed at /opt/devlab/lib/gitea.sh: a Gitea server
# with Gitea Actions (D43), its runner and the tools jobs need (D46), next to a one-node cluster to
# deploy to (D44, k8s.sh). vms/ci-cloud-init.yaml runs devlab_ci_provision once; everything is
# checked against a pinned SHA-256 or digest (D49) and part of `clean`. Lab setups call
# devlab_ci_reset.
#
# Inside the VM everything uses the name `ci` (http://ci:3000); the learner's browser uses the VM's
# address. Every step returns on failure by itself, so the helpers are safe in `if` / `||` too.

# shellcheck source=/dev/null
source "$(dirname "${BASH_SOURCE[0]}")/k8s.sh"

# The cluster here: one node, nothing but what checks need, images from Gitea's registry.
# shellcheck disable=SC2034 # k8s.sh reads them
{
  DEVLAB_K8S_AGENTS=0
  DEVLAB_K8S_LAB_IMAGES=no
  DEVLAB_K8S_LIBRARY_IMAGES=("alpine:3.25")
  DEVLAB_K8S_VM_REGISTRY=ci:3000
}

# Pinned versions (2026-12-16). Bump by PR.
DEVLAB_GITEA_VERSION=28.4.0
DEVLAB_GITEA_SHA256_amd64=154e775bd6bb589fc14cd93a689d8fbc64090aaa3ec537f0e3af298b13c6d386
DEVLAB_GITEA_SHA256_arm64=5f8aad6a9fdb115170afc6691cb7dcb5f492dea82c5224385622cff093f66dbb
DEVLAB_RUNNER_VERSION=6.2.0
DEVLAB_RUNNER_SHA256_amd64=716b7496e02ab2ae394eeb2e5fe303bea2c69beaa50d00f8472941eea6b1103e
DEVLAB_RUNNER_SHA256_arm64=30cc2c10333dc32eb7f008b903d189af0a256b24e34f752c4f14907b0287ebb4
DEVLAB_GO_VERSION=1.26.12
DEVLAB_GO_SHA256_amd64=625e6b3f7170876645a980a9c5813c1bba8b3182ba2d06f002b8dcbb599b9f1f
DEVLAB_GO_SHA256_arm64=f9d17b1a3568a74cf5ff519f43de64dd6b90460fb0fc875324b3df8aba991428
# Node.js runs JavaScript actions such as actions/checkout.
DEVLAB_NODE_VERSION=26.15.0
DEVLAB_NODE_SHA256_amd64=8cca2e7a67e8e7d21ba7929638b18c5ad1c77a3229c1105b687dd1522b7c3fc6
DEVLAB_NODE_SHA256_arm64=9e5b85bcf94d014fa1790a3215f9d72974ad5832fa9f9b9459fa01d415fd30af
# actions/checkout v7.0.1; git checks the content against the commit id.
DEVLAB_CHECKOUT_COMMIT=3d3c42e5aac5ba805825da76410c181273ba90b1
DEVLAB_CHECKOUT_TAG=v7

DEVLAB_GITEA_URL=http://ci:3000
# Where Gitea itself listens, behind devlab_guard.
DEVLAB_GITEA_BEHIND=13000
DEVLAB_GITEA_HOME=/var/lib/gitea
DEVLAB_GITEA_STATE=/var/lib/devlab/gitea
# The learner's login for the web page. Not a secret: the VM is throwaway, on Multipass's private
# network. Other programs on the learner's computer can reach it, so nothing private belongs into it.
# devlab_guard refuses foreign host names (D51). What a website can send straight to the VM's address
# is limited by the servers' own CSRF and CORS rules, so leave those on.
DEVLAB_GITEA_LEARNER_PASSWORD=learner-devlab

# devlab_ci_packages [package...]: what Node.js (libatomic1) and devlab_guard (nginx) need, and more.
devlab_ci_packages() {
  # Ubuntu's own nginx service must never start: port 80 belongs to the cluster.
  systemctl mask nginx >/dev/null 2>&1
  devlab_apt_install libatomic1 nginx "$@"
}

# What the web servers here answer to (D51), as nginx sees it in "<client> <own address> <host>": an
# IP address, or the VM's name, and that only from inside the VM: on a strange network, somebody else
# may answer for a short name like `ci`.
DEVLAB_GUARD_ADDRESS='^[^ ]+ [^ ]+ ([0-9]{1,3}([.][0-9]{1,3}){3}|[[][0-9a-f:.]+[]])$'
DEVLAB_GUARD_INSIDE='^([^ ]+) \1 (ci|gitlab|localhost)$'

# devlab_guard <service> <port> <port behind>: nginx on <port> in front of the web pages of <service>,
# which listens on 127.0.0.1:<port behind>. A website that points its own name at the VM (DNS
# rebinding), to use the login that everybody knows, gets 403. It starts and stops with the service.
devlab_guard() {
  local service=$1 port=$2 behind=$3 run=/run/devlab-guard-$1
  [ -x /usr/sbin/nginx ] || return 1
  install -d -m 755 /etc/devlab-guard || return 1
  cat >"/etc/devlab-guard/$service.conf" <<NGINX || return 1
worker_processes 1;
pid $run/nginx.pid;
events {}
http {
  access_log off;
  server_tokens off;
  default_type text/plain;
  client_body_temp_path $run/body;
  proxy_temp_path $run/proxy;
  fastcgi_temp_path $run/fastcgi;
  uwsgi_temp_path $run/uwsgi;
  scgi_temp_path $run/scgi;
  map \$http_upgrade \$connection_upgrade {
    default upgrade;
    "" "";
  }
  server {
    listen $port;
    listen [::]:$port;
    set \$who "\$remote_addr \$server_addr \$host";
    if (\$who !~ "$DEVLAB_GUARD_INSIDE|$DEVLAB_GUARD_ADDRESS") {
      return 403 "This page only answers at the address of the VM: http://\$server_addr:$port/\n";
    }
    # Image layers, git pushes and Jenkins's command line: any size, passed on as it comes.
    client_max_body_size 0;
    location / {
      proxy_pass http://127.0.0.1:$behind;
      proxy_http_version 1.1;
      proxy_request_buffering off;
      proxy_buffering off;
      proxy_read_timeout 1h;
      proxy_send_timeout 1h;
      proxy_set_header Host \$http_host;
      proxy_set_header X-Real-IP \$remote_addr;
      proxy_set_header X-Forwarded-For \$remote_addr;
      proxy_set_header X-Forwarded-Proto http;
      proxy_set_header Upgrade \$http_upgrade;
      proxy_set_header Connection \$connection_upgrade;
    }
  }
}
NGINX
  cat >/etc/systemd/system/devlab-guard@.service <<'UNIT' || return 1
[Unit]
Description=devlab: refuses foreign host names in front of %i
After=%i.service
PartOf=%i.service
StartLimitIntervalSec=0

[Service]
User=www-data
RuntimeDirectory=devlab-guard-%i
ExecStart=/usr/sbin/nginx -e stderr -c /etc/devlab-guard/%i.conf -g 'daemon off;'
Restart=always
RestartSec=1

[Install]
WantedBy=%i.service
UNIT
  systemctl daemon-reload && systemctl enable "devlab-guard@$service" >/dev/null 2>&1
}

# devlab_guard_test <url>: whether a foreign host name is refused. Every script here uses the right
# name, so nothing else would show that the guard is gone. <url> must be a page that the server itself
# shows to everybody.
devlab_guard_test() {
  local code
  code=$(curl -s -m 30 -o /dev/null -w '%{http_code}' -H 'Host: devlab.invalid' "$1")
  if [ "$code" != 403 ]; then
    echo "Note: ${1%/*} is not protected from other websites (answer $code instead of 403)." >&2
    return 1
  fi
}

# devlab_gitea_guard: the guard for Gitea, also in VMs created by devlab 0.5.0, where Gitea itself
# listens on port 3000. Call it while Gitea is stopped.
devlab_gitea_guard() {
  devlab_guard gitea 3000 "$DEVLAB_GITEA_BEHIND" || return 1
  sed -i "s/^HTTP_PORT = 3000\$/HTTP_ADDR = 127.0.0.1\nHTTP_PORT = $DEVLAB_GITEA_BEHIND/" /etc/gitea/app.ini
}

# devlab_go_install: Go in /usr/local (the VM `gitlab` uses it too).
devlab_go_install() {
  local arch sha dir
  arch=$(dpkg --print-architecture) || return 1
  case "$arch" in
  amd64) sha=$DEVLAB_GO_SHA256_amd64 ;;
  arm64) sha=$DEVLAB_GO_SHA256_arm64 ;;
  *)
    echo "devlab: no Go for $arch" >&2
    return 1
    ;;
  esac
  dir=$(mktemp -d) || return 1
  devlab_k8s_fetch "https://go.dev/dl/go$DEVLAB_GO_VERSION.linux-$arch.tar.gz" "$sha" "$dir/go.tar.gz" || return 1
  rm -rf /usr/local/go
  tar -C /usr/local --no-same-owner -xzf "$dir/go.tar.gz" || return 1
  ln -sf /usr/local/go/bin/go /usr/local/go/bin/gofmt /usr/local/bin/ || return 1
  rm -rf "$dir"
}

# devlab_ci_tools: Gitea, its runner, Go and Node.js in /usr/local.
devlab_ci_tools() {
  local arch node_arch dir gitea_sha runner_sha node_sha
  arch=$(dpkg --print-architecture) || return 1
  case "$arch" in
  amd64)
    node_arch=x64 gitea_sha=$DEVLAB_GITEA_SHA256_amd64 runner_sha=$DEVLAB_RUNNER_SHA256_amd64
    node_sha=$DEVLAB_NODE_SHA256_amd64
    ;;
  arm64)
    node_arch=arm64 gitea_sha=$DEVLAB_GITEA_SHA256_arm64 runner_sha=$DEVLAB_RUNNER_SHA256_arm64
    node_sha=$DEVLAB_NODE_SHA256_arm64
    ;;
  *)
    echo "devlab: no Gitea build for $arch" >&2
    return 1
    ;;
  esac
  devlab_ci_packages git jq xz-utils || return 1
  dir=$(mktemp -d) || return 1
  devlab_k8s_fetch "https://github.com/go-gitea/gitea/releases/download/v$DEVLAB_GITEA_VERSION/gitea-$DEVLAB_GITEA_VERSION-linux-$arch" \
    "$gitea_sha" "$dir/gitea" || return 1
  devlab_k8s_fetch "https://gitea.com/gitea/runner/releases/download/v$DEVLAB_RUNNER_VERSION/gitea-runner-$DEVLAB_RUNNER_VERSION-linux-$arch" \
    "$runner_sha" "$dir/gitea-runner" || return 1
  devlab_k8s_fetch "https://nodejs.org/dist/v$DEVLAB_NODE_VERSION/node-v$DEVLAB_NODE_VERSION-linux-$node_arch.tar.xz" \
    "$node_sha" "$dir/node.tar.xz" || return 1
  install -m 755 "$dir/gitea" "$dir/gitea-runner" /usr/local/bin/ || return 1
  rm -rf /usr/local/lib/nodejs
  install -d -m 755 /usr/local/lib/nodejs || return 1
  tar -C /usr/local/lib/nodejs --no-same-owner --strip-components=1 -xJf "$dir/node.tar.xz" || return 1
  ln -sf /usr/local/lib/nodejs/bin/node /usr/local/bin/ || return 1
  rm -rf "$dir"
  devlab_go_install
}

# devlab_ci_node: checks that Node.js starts (see devlab_ci_packages), and tells the runner to use it.
# By itself, the runner downloads another one (120 MB) for every fresh lab, and without internet all
# runs fail.
devlab_ci_node() {
  node --version >/dev/null 2>&1 || return 1
  install -d -o root -g gitea-runner -m 750 /etc/gitea-runner || return 1
  printf 'runner:\n  node_download: false\n' >/etc/gitea-runner/config.yaml || return 1
  chmod 644 /etc/gitea-runner/config.yaml || return 1
  sed -i 's#^ExecStart=.*#ExecStart=/usr/local/bin/gitea-runner daemon --config /etc/gitea-runner/config.yaml#' \
    /etc/systemd/system/gitea-runner.service
}

# devlab_gitea <args...>: Gitea's own command line, as its user.
devlab_gitea() {
  runuser -u git -- env HOME="$DEVLAB_GITEA_HOME" GITEA_WORK_DIR="$DEVLAB_GITEA_HOME" \
    /usr/local/bin/gitea --config /etc/gitea/app.ini "$@"
}

devlab_gitea_install() {
  id git &>/dev/null || useradd --system --home-dir "$DEVLAB_GITEA_HOME" --shell /bin/bash git || return 1
  install -d -o git -g git -m 750 "$DEVLAB_GITEA_HOME" || return 1
  install -d -o root -g git -m 770 /etc/gitea || return 1
  cat >/etc/gitea/app.ini <<INI || return 1
APP_NAME = Acme Tea Co.
RUN_USER = git
WORK_PATH = $DEVLAB_GITEA_HOME

[server]
HTTP_ADDR = 127.0.0.1
HTTP_PORT = $DEVLAB_GITEA_BEHIND
DOMAIN = ci
ROOT_URL = $DEVLAB_GITEA_URL/
; Links for whoever asks: http://ci:3000 for git and the runner, the VM's address for the browser.
PUBLIC_URL_DETECTION = auto
DISABLE_SSH = true
LFS_START_SERVER = false
OFFLINE_MODE = true

[database]
DB_TYPE = sqlite3

[security]
INSTALL_LOCK = true
SECRET_KEY = $(devlab_gitea_secret SECRET_KEY)
INTERNAL_TOKEN = $(devlab_gitea_secret INTERNAL_TOKEN)

[oauth2]
JWT_SECRET = $(devlab_gitea_secret JWT_SECRET)

[service]
DISABLE_REGISTRATION = true

[repository]
DEFAULT_BRANCH = main
; The first push to a new name creates the repository (tutorials use it).
ENABLE_PUSH_CREATE_USER = true
DEFAULT_PUSH_CREATE_PRIVATE = false

[actions]
ENABLED = true
DEFAULT_ACTIONS_URL = self
; In 5.3 a run waits for the learner's runner, perhaps until after the weekend.
ABANDONED_JOB_TIMEOUT = 720h

[update_checker]
ENABLED = false

[log]
LEVEL = warn
INI
  chown root:git /etc/gitea/app.ini && chmod 640 /etc/gitea/app.ini || return 1
  cat >/etc/systemd/system/gitea.service <<'UNIT' || return 1
[Unit]
Description=Gitea
After=network.target

[Service]
User=git
Group=git
WorkingDirectory=/var/lib/gitea
Environment=HOME=/var/lib/gitea GITEA_WORK_DIR=/var/lib/gitea
ExecStart=/usr/local/bin/gitea web --config /etc/gitea/app.ini
Restart=always
RestartSec=2

[Install]
WantedBy=multi-user.target
UNIT
  devlab_gitea_guard || return 1
  systemctl enable --now gitea >/dev/null 2>&1 || return 1
  devlab_gitea_wait 120 && devlab_guard_test "$DEVLAB_GITEA_URL/"
}

devlab_gitea_secret() { /usr/local/bin/gitea generate secret "$1"; }

# devlab_gitea_wait <seconds>: until Gitea answers.
devlab_gitea_wait() {
  local deadline=$((SECONDS + ${1:-60}))
  until curl -fs -m 3 -o /dev/null "$DEVLAB_GITEA_URL/api/healthz"; do
    if [ "$SECONDS" -ge "$deadline" ]; then
      echo "devlab: Gitea doesn't answer:" >&2
      journalctl -u gitea -u devlab-guard@gitea -n 20 --no-pager >&2
      return 1
    fi
    sleep 1
  done
}

# devlab_gitea_api <METHOD> <path> [JSON]: Gitea's API as the account `devlab` (an administrator).
# Prints the answer; non-zero for an HTTP error. The token goes in through a file descriptor, so
# it isn't visible in the process list.
devlab_gitea_api() {
  local method=$1 path=$2
  local -a data=()
  if [ $# -ge 3 ]; then data=(-H 'Content-Type: application/json' --data-binary "$3"); fi
  curl -fsS -m 30 -X "$method" "${data[@]}" \
    -K <(printf 'header = "Authorization: token %s"\n' "$(cat "$DEVLAB_GITEA_STATE/token")") \
    "$DEVLAB_GITEA_URL/api/v1$path"
}

# devlab_gitea_accounts: devlab (administrator, random password, for setup and checks) and learner,
# the organization acme with the learner as an owner, and actions/checkout as a local repository.
devlab_gitea_accounts() {
  local dir commit
  install -d -m 700 "$DEVLAB_GITEA_STATE" || return 1
  devlab_gitea admin user create --admin --username devlab --email devlab@ci.invalid \
    --random-password --must-change-password=false >/dev/null || return 1
  (umask 077 && devlab_gitea admin user generate-access-token --username devlab --token-name devlab \
    --scopes all --raw >"$DEVLAB_GITEA_STATE/token") || return 1
  devlab_gitea admin user create --username learner --email learner@ci.invalid \
    --password "$DEVLAB_GITEA_LEARNER_PASSWORD" --must-change-password=false >/dev/null || return 1
  devlab_gitea_api POST /orgs '{"username":"actions","visibility":"public"}' >/dev/null || return 1
  devlab_gitea_api POST /orgs/actions/repos '{"name":"checkout","default_branch":"main"}' >/dev/null || return 1
  # Its own workflows must not run here: they would keep the only runner busy.
  devlab_gitea_api PATCH /repos/actions/checkout '{"has_actions":false}' >/dev/null || return 1
  dir=$(mktemp -d) || return 1
  git init -q --bare "$dir" || return 1
  # Git checks what it fetches against the commit id. Gitea refuses a history that is cut off, so
  # the same files go in as one new commit.
  git -C "$dir" fetch -q --depth 1 https://github.com/actions/checkout "$DEVLAB_CHECKOUT_COMMIT" || return 1
  commit=$(git -C "$dir" -c user.name=devlab -c user.email=devlab@ci.invalid commit-tree \
    -m "actions/checkout $DEVLAB_CHECKOUT_TAG ($DEVLAB_CHECKOUT_COMMIT)" "$DEVLAB_CHECKOUT_COMMIT^{tree}") || return 1
  devlab_gitea_git "$dir" push -q "$DEVLAB_GITEA_URL/actions/checkout" \
    "$commit:refs/heads/main" "$commit:refs/tags/$DEVLAB_CHECKOUT_TAG" || return 1
  rm -rf "$dir"
}

# devlab_gitea_git <dir> <git args...>: git as the account `devlab`.
devlab_gitea_git() {
  local dir=$1
  shift
  # shellcheck disable=SC2016 # git runs the helper later
  DEVLAB_TOKEN=$(cat "$DEVLAB_GITEA_STATE/token") git -C "$dir" -c credential.helper= \
    -c credential.helper='!f() { echo username=devlab; echo "password=$DEVLAB_TOKEN"; }; f' "$@"
}

# devlab_runner_install: the runner as a service (D46). Jobs run as the user gitea-runner, which may
# use Docker; on a real server that is as good as root, see lab 5.3.
devlab_runner_install() {
  id gitea-runner &>/dev/null ||
    useradd --system --home-dir /var/lib/gitea-runner --create-home --shell /bin/bash gitea-runner || return 1
  usermod -aG docker gitea-runner || return 1
  install -d -o root -g gitea-runner -m 750 /etc/gitea-runner || return 1
  local token
  token=$(devlab_gitea actions generate-runner-token) || return 1
  (cd /var/lib/gitea-runner && runuser -u gitea-runner -- env HOME=/var/lib/gitea-runner \
    GITEA_RUNNER_REGISTRATION_TOKEN="$token" /usr/local/bin/gitea-runner register --no-interactive \
    --instance "$DEVLAB_GITEA_URL" --name ci --labels ubuntu-latest:host) || return 1
  cat >/etc/systemd/system/gitea-runner.service <<'UNIT' || return 1
[Unit]
Description=Gitea runner
After=network.target gitea.service docker.service

[Service]
User=gitea-runner
WorkingDirectory=/var/lib/gitea-runner
Environment=HOME=/var/lib/gitea-runner
Environment=GOTOOLCHAIN=local
ExecStart=/usr/local/bin/gitea-runner daemon
Restart=always
RestartSec=2

[Install]
WantedBy=multi-user.target
UNIT
  devlab_ci_node || return 1
  systemctl daemon-reload && systemctl enable --now gitea-runner >/dev/null 2>&1
}

# ---------------------------------------------------------------------------------------------
# Provision and reset

# Docker on the VM may use Gitea's registry over plain HTTP, under this one name only. localhost:5000
# (the cluster's own registry) has to be in the list too: with a list, Docker's exception for
# localhost is gone.
devlab_ci_docker_registry() {
  install -d -m 755 /etc/docker || return 1
  echo '{ "insecure-registries": ["ci:3000", "localhost:5000"] }' >/etc/docker/daemon.json || return 1
  systemctl restart docker
}

# What Gitea and the runner look like before any lab. devlab_ci_reset puts exactly this back, so a
# lab can do whatever it wants to accounts, repositories, packages and runners.
DEVLAB_CI_CLEAN=/var/cache/devlab/ci-clean.tar

devlab_ci_save() {
  systemctl stop gitea-runner gitea || return 1
  install -d -m 755 "${DEVLAB_CI_CLEAN%/*}" || return 1
  (umask 077 && tar -C / -cf "$DEVLAB_CI_CLEAN" var/lib/gitea var/lib/gitea-runner var/lib/devlab/gitea \
    etc/gitea etc/systemd/system/gitea-runner.service) || return 1
  systemctl start gitea && devlab_gitea_wait 60 && systemctl start gitea-runner
}

# devlab_ci_provision: everything, once, from cloud-init.
devlab_ci_provision() {
  grep -qE '[[:space:]]ci$' /etc/hosts || echo '127.0.0.1 ci' >>/etc/hosts
  devlab_docker_install || return 1
  devlab_ci_docker_registry || return 1
  devlab_ci_tools || return 1
  devlab_gitea_install || return 1
  devlab_gitea_accounts || return 1
  devlab_runner_install || return 1
  devlab_ci_save || return 1
  devlab_k8s_provision
}

# devlab_ci_reset: for setup scripts. Gitea, its registry and the runner as they were in `clean`, no
# namespace left from another lab, and the learner's folders empty.
devlab_ci_reset() {
  local ns
  # Only lab 5.5 runs Jenkins, and starts it itself (jenkins.sh).
  systemctl disable --now jenkins >/dev/null 2>&1 || true
  # What lab 5.3 adds and takes away: the learner's own runner goes, the module's comes back.
  systemctl disable --now runner >/dev/null 2>&1 || true
  rm -f /etc/systemd/system/runner.service
  pkill -KILL -x gitea-runner 2>/dev/null || true
  if id runner >/dev/null 2>&1; then userdel -r runner >/dev/null 2>&1; fi
  rm -rf /var/lib/runner
  systemctl stop gitea-runner gitea 2>/dev/null || true
  # What an interrupted check wanted to go back to (hello-repo.sh, jenkins.sh).
  rm -rf /var/lib/devlab/check-hello /var/lib/devlab/jenkins/first-build /var/lib/devlab/jenkins/released
  rm -rf /var/lib/gitea /var/lib/gitea-runner "$DEVLAB_GITEA_STATE" || return 1
  tar -C / -xpf "$DEVLAB_CI_CLEAN" || return 1
  # VMs created by devlab 0.5.0 lack two packages. Without internet, such a VM goes on as before.
  if ! node --version >/dev/null 2>&1 || [ ! -x /usr/sbin/nginx ]; then
    echo "Installing two missing packages..."
    devlab_ci_packages >/var/log/devlab-packages.log 2>&1 ||
      echo "That didn't work (no internet?); the lab goes on without them." >&2
  fi
  devlab_ci_node || echo "Node.js doesn't start; the runner will download its own." >&2
  devlab_gitea_guard || true # devlab_guard_test tells
  systemctl daemon-reload || return 1
  systemctl enable --now gitea >/dev/null 2>&1 || return 1
  devlab_gitea_wait 60 || return 1
  devlab_guard_test "$DEVLAB_GITEA_URL/" || true
  systemctl enable --now gitea-runner >/dev/null 2>&1 || return 1
  echo "Waiting for the cluster..."
  if ! devlab_k8s_wait 240; then
    echo "Creating the cluster again (about a minute)..."
    devlab_k8s_create || return 1
  fi
  for ns in $(kubectl get namespaces -o name | grep -vE '/(default|kube-.*)$'); do
    kubectl delete "$ns" --timeout=120s >/dev/null || return 1
  done
  docker image ls -q 'ci:3000/*/*' | sort -u | xargs -r docker image rm -f >/dev/null 2>&1
  rm -rf /home/learner/hello /home/learner/answers /home/learner/practice /home/learner/.git-credentials
  install -d -o learner -g learner -m 755 /home/learner/answers
}
