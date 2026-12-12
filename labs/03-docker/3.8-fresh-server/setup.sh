#!/usr/bin/env bash
# Lab 3.8 (docker), boss: "a new server" (D32). The stack's files are put in ~/shopstack as the
# last admin left them (four faults, the password in compose.yaml), then Docker is removed:
# `apt-get purge` of the packages, Docker's apt source, key and package lists, and the docker
# group. Images (/var/lib/containerd) and the cached .debs stay, so the reinstall and the stack
# need no Docker Hub pulls. `purge`, not `remove`: after a `remove` the reinstall skips creating
# the docker group and docker.socket fails (spike (j)).
# Safe to run more than once, also after a learner's own install (docker-ce or Ubuntu's docker.io).
set -euo pipefail
# shellcheck source=/dev/null
source /opt/devlab/lib/docker.sh
# shellcheck source=/dev/null
source /opt/devlab/lib/shop.sh

LAB=3.8-fresh-server
A=/var/lib/devlab/$LAB
P=/home/learner/shopstack
CACHED_JAR=/var/cache/devlab/shop-$DEVLAB_SHOP_VERSION.jar
# Every package a Docker install can bring: Docker's own and Ubuntu's.
DOCKER_PKGS=(docker-ce docker-ce-cli docker-ce-rootless-extras containerd.io docker-buildx-plugin
  docker-compose-plugin docker.io docker-compose-v2 docker-buildx docker-compose containerd runc)

purge_docker() {
  local pkgs f
  systemctl stop docker.socket docker.service containerd.service >/dev/null 2>&1 || true
  # Installed or half-removed ("rc") ones only; dpkg-query fails for names it never saw.
  pkgs=$(dpkg-query -W -f='${binary:Package} ${db:Status-Abbrev}\n' "${DOCKER_PKGS[@]}" 2>/dev/null |
    awk '$2 ~ /^[ir]/ { print $1 }' || true)
  if [ -n "$pkgs" ]; then
    # shellcheck disable=SC2086 # one word per package
    DEBIAN_FRONTEND=noninteractive apt-get purge -y "${DEVLAB_APT_OPTS[@]}" $pkgs
  fi
  if command -v snap >/dev/null 2>&1 && snap list docker >/dev/null 2>&1; then
    snap remove --purge docker
  fi
  # Docker's apt source under any file name, its key, and apt's lists of that repository (so
  # `apt-get install docker-ce` doesn't work until the learner adds the repository).
  for f in /etc/apt/sources.list.d/*; do
    if [ -f "$f" ] && grep -q 'download\.docker\.com' "$f"; then
      rm -f "$f"
    fi
  done
  if [ -f /etc/apt/sources.list ]; then
    sed -i '/download\.docker\.com/d' /etc/apt/sources.list
  fi
  rm -f /etc/apt/keyrings/docker.asc /etc/apt/keyrings/docker.gpg /etc/apt/trusted.gpg.d/docker*.gpg \
    /etc/apt/trusted.gpg.d/docker*.asc /usr/share/keyrings/docker*.gpg /var/lib/apt/lists/download.docker.com_*
  if getent group docker >/dev/null; then
    groupdel docker
  fi
}

# 1. Docker as devlab installed it, with the pinned images (a learner's earlier install may be
#    another one, or none).
if [ "$(dpkg-query -W -f='${db:Status-Abbrev}' docker-ce 2>/dev/null || true)" != "ii " ] ||
  { command -v snap >/dev/null 2>&1 && snap list docker >/dev/null 2>&1; }; then
  purge_docker
  devlab_docker_install
fi
systemctl enable --now containerd.service docker.service
devlab_docker_reset

# 2. The last admin's project.
install -d -m 755 /var/cache/devlab
devlab_fetch_shop_jar "$CACHED_JAR"
# `head` closes the pipe early (SIGPIPE for `tr`); `|| true` keeps pipefail out of it.
password=$(tr -dc 'A-Za-z0-9' </dev/urandom | head -c 20 || true)
rm -rf "$P" "$A"
install -d -m 700 "$A"
printf '%s\n' "$password" >"$A/old-password"
chmod 600 "$A/old-password"
install -d -m 755 "$P" "$P/shop" "$P/nginx"
install -m 644 "$CACHED_JAR" "$P/shop/shop.jar"
install -m 644 files/Dockerfile "$P/shop/Dockerfile"
install -m 644 files/default.conf "$P/nginx/default.conf"
install -m 644 files/env.example "$P/.env.example"
sed "s/@PASSWORD@/$password/" files/compose.yaml >"$P/compose.yaml"
chmod 644 "$P/compose.yaml"
chown -R learner:learner "$P"

# 3. "A new server": no Docker.
purge_docker
echo "Lab ready: ~/shopstack from the last admin; Docker is not installed (images still on disk)."
