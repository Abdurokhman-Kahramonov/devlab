#!/usr/bin/env bash
# devlab helper for labs that run the demo shop (project.md 11), installed at
# /opt/devlab/lib/shop.sh. Setup scripts: `source /opt/devlab/lib/shop.sh; devlab_install_shop`.
#
# Java comes from Ubuntu's archive (D12); shop.jar from the pinned GitHub Release, checked against
# its SHA-256 (D4). Idempotent: does nothing that is already done.

# shellcheck source=/dev/null
source "$(dirname "${BASH_SOURCE[0]}")/apt.sh"

DEVLAB_SHOP_VERSION=apps-v0.1.0
DEVLAB_SHOP_URL="https://github.com/Abdurokhman-Kahramonov/devlab/releases/download/${DEVLAB_SHOP_VERSION}/shop.jar"
DEVLAB_SHOP_SHA256=c0f928c89a946fa04a18a44cdfc2d9ab4cd0d417e2fcbe0873229a2549e0d3d3
DEVLAB_SHOP_JAR=/opt/shop/shop.jar
# Module 2's web VMs and the docker VM download the jar here once in cloud-init, so it is part of
# `clean` and no Start or Reset downloads it again (D28, D41). Root-owned.
DEVLAB_SHOP_CACHE=/var/cache/devlab/shop-$DEVLAB_SHOP_VERSION.jar

# devlab_shop_jar_ok <file>: true if <file> is the pinned jar.
devlab_shop_jar_ok() {
  test -f "$1" && echo "$DEVLAB_SHOP_SHA256  $1" | sha256sum -c --quiet - >/dev/null 2>&1
}

# devlab_fetch_shop_jar <dest>: the released shop.jar at <dest> (mode 644, owned by root), checked
# against its SHA-256 (D4); a file that already verifies is kept, and the VM's cached copy is used
# instead of a download when there is one. No Java, no user: Module 3 copies
# the jar into images (D30). Returns non-zero on failure, so it is safe in `if` / `||`.
devlab_fetch_shop_jar() {
  local dest=$1
  if ! devlab_shop_jar_ok "$dest" && devlab_shop_jar_ok "$DEVLAB_SHOP_CACHE"; then
    cp "$DEVLAB_SHOP_CACHE" "$dest" || return 1
  elif ! devlab_shop_jar_ok "$dest"; then
    echo "Downloading shop.jar ($DEVLAB_SHOP_VERSION)..."
    curl -fsSL --proto '=https' --proto-redir '=https' --retry 3 --connect-timeout 20 \
      --speed-limit 1000 --speed-time 60 --max-time 600 -o "$dest.tmp" "$DEVLAB_SHOP_URL" || { rm -f "$dest.tmp"; return 1; }
    if ! devlab_shop_jar_ok "$dest.tmp"; then
      rm -f "$dest.tmp"
      echo "shop.jar download is corrupt (SHA-256 mismatch)." >&2
      return 1
    fi
    mv "$dest.tmp" "$dest" || return 1
  fi
  chown root:root "$dest" && chmod 644 "$dest"
}

devlab_install_shop() {
  if ! command -v java >/dev/null; then
    echo "Installing Java 21 (up to a minute)..."
    # From the VM's package cache when it has one (Module 2, D21), else downloaded.
    devlab_apt_install --no-install-recommends openjdk-21-jre-headless
  fi
  install -d -m 755 /opt/shop
  devlab_fetch_shop_jar "$DEVLAB_SHOP_JAR" || return 1
  if ! id shop &>/dev/null; then
    useradd --system --no-create-home --home-dir /opt/shop --shell /usr/sbin/nologin shop
  fi
}

# True when what listens on :8080 belongs to shop.service, not to a java started by hand.
devlab_port_8080_is_service() {
  local pid
  pid=$(ss -ltnpH 'sport = :8080' | grep -o 'pid=[0-9]*' | head -n 1 | cut -d= -f2)
  test -n "$pid" && grep -q '/shop\.service$' "/proc/$pid/cgroup"
}

# Waits until the shop answers its health check on localhost:8080 (default 120 s).
devlab_wait_shop() {
  local secs=${1:-120}
  for _ in $(seq "$secs"); do
    if curl -fs -m 5 localhost:8080/actuator/health >/dev/null; then
      return 0
    fi
    sleep 1
  done
  return 1
}
