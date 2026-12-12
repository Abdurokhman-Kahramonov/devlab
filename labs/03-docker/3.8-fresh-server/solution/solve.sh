#!/usr/bin/env bash
# Lab 3.8: Docker Engine from Docker's apt repository (as in Docker's install guide for Ubuntu,
# deb822 source, key checked by fingerprint), then the stack's four faults and the password.
set -euo pipefail
# shellcheck source=/dev/null
source /opt/devlab/lib/docker.sh

FPR=9DC858229FC7DD38854AE2D88D81803C0EBFCD88
P=/home/learner/shopstack

# Download, check the fingerprint, and only then put the key where apt trusts it.
tmp=$(mktemp -d)
trap 'rm -rf "$tmp"' EXIT
curl -fsSL --proto '=https' --proto-redir '=https' https://download.docker.com/linux/ubuntu/gpg -o "$tmp/docker.asc"
keyinfo=$(GNUPGHOME=$tmp gpg --batch --show-keys --with-colons "$tmp/docker.asc")
grep -q "^fpr:::::::::$FPR:" <<<"$keyinfo" || {
  echo "the downloaded key is not Docker's" >&2
  exit 1
}
install -m 0755 -d /etc/apt/keyrings
install -m 0644 "$tmp/docker.asc" /etc/apt/keyrings/docker.asc
# shellcheck source=/dev/null
codename=$(. /etc/os-release && echo "${UBUNTU_CODENAME:-$VERSION_CODENAME}")
cat >/etc/apt/sources.list.d/docker.sources <<SOURCES
Types: deb
URIs: https://download.docker.com/linux/ubuntu
Suites: $codename
Components: stable
Signed-By: /etc/apt/keyrings/docker.asc
SOURCES
apt-get update -q
# devlab's pinned versions: their .debs are still in apt's cache, so nothing is downloaded. A
# learner installing the newest version gets the same result.
DEBIAN_FRONTEND=noninteractive apt-get install -y -q \
  "docker-ce=$DEVLAB_DOCKER_VERSION" "docker-ce-cli=$DEVLAB_DOCKER_VERSION" \
  "containerd.io=$DEVLAB_CONTAINERD_VERSION" "docker-buildx-plugin=$DEVLAB_BUILDX_VERSION" \
  "docker-compose-plugin=$DEVLAB_COMPOSE_VERSION"
systemctl enable --now containerd.service docker.service
usermod -aG docker learner

cd "$P"
# The password moves to .env (mode 600); compose.yaml only refers to it.
password=$(sed -n 's/^ *POSTGRES_PASSWORD: *"\{0,1\}\([^"]*\)"\{0,1\} *$/\1/p' compose.yaml | head -n 1)
printf 'DB_PASSWORD=%s\n' "$password" >.env
chown learner:learner .env
chmod 600 .env
# shellcheck disable=SC2016 # ${DB_PASSWORD} is for Compose, not this shell
sed -i \
  -e 's|^\( *POSTGRES_PASSWORD:\).*|\1 ${DB_PASSWORD}|' \
  -e 's|^\( *DB_PASSWORD:\).*|\1 ${DB_PASSWORD}|' \
  -e 's|jdbc:postgresql://localhost:5432/shop|jdbc:postgresql://db:5432/shop|' \
  -e 's|dbdata:/var/lib/postgres$|dbdata:/var/lib/postgresql/data|' \
  compose.yaml
# Redis stays inside the stack: drop cache's ports.
sed -i '/^  cache:/,/^$/{/^    ports:$/d;/6379:6379/d}' compose.yaml
sed -i 's|proxy_pass http://shop:8000;|proxy_pass http://shop:8080;|' nginx/default.conf

docker compose up -d --wait --wait-timeout 300
