#!/usr/bin/env bash
# devlab helper for labs that run the demo shop (project.md 11), installed at
# /opt/devlab/lib/shop.sh. Setup scripts: `source /opt/devlab/lib/shop.sh; devlab_install_shop`.
#
# Java comes from Ubuntu's archive (D12); shop.jar from the pinned GitHub Release, checked against
# its SHA-256 (D4). Idempotent: does nothing that is already done.

DEVLAB_SHOP_VERSION=apps-v0.1.0
DEVLAB_SHOP_URL="https://github.com/Abdurokhman-Kahramonov/devlab/releases/download/${DEVLAB_SHOP_VERSION}/shop.jar"
DEVLAB_SHOP_SHA256=c0f928c89a946fa04a18a44cdfc2d9ab4cd0d417e2fcbe0873229a2549e0d3d3
DEVLAB_SHOP_JAR=/opt/shop/shop.jar

devlab_install_shop() {
  if ! command -v java >/dev/null; then
    echo "Installing Java 21 from the Ubuntu archive (about a minute)..."
    # Lock timeout: on a VM's first boot, cloud-init or unattended-upgrades may still hold apt.
    apt-get update -q -o DPkg::Lock::Timeout=300
    DEBIAN_FRONTEND=noninteractive apt-get install -y -q -o DPkg::Lock::Timeout=300 \
      --no-install-recommends openjdk-21-jre-headless
  fi
  install -d -m 755 /opt/shop
  if ! { test -f "$DEVLAB_SHOP_JAR" && echo "$DEVLAB_SHOP_SHA256  $DEVLAB_SHOP_JAR" | sha256sum -c --quiet - >/dev/null 2>&1; }; then
    echo "Downloading shop.jar ($DEVLAB_SHOP_VERSION)..."
    curl -fsSL --retry 3 --connect-timeout 20 --max-time 600 -o "$DEVLAB_SHOP_JAR.tmp" "$DEVLAB_SHOP_URL"
    if ! echo "$DEVLAB_SHOP_SHA256  $DEVLAB_SHOP_JAR.tmp" | sha256sum -c --quiet -; then
      rm -f "$DEVLAB_SHOP_JAR.tmp"
      echo "shop.jar download is corrupt (SHA-256 mismatch)." >&2
      return 1
    fi
    mv "$DEVLAB_SHOP_JAR.tmp" "$DEVLAB_SHOP_JAR"
  fi
  chmod 644 "$DEVLAB_SHOP_JAR"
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
    if curl -fs localhost:8080/actuator/health >/dev/null; then
      return 0
    fi
    sleep 1
  done
  return 1
}
