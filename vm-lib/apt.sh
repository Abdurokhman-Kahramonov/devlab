#!/usr/bin/env bash
# devlab apt helpers, installed at /opt/devlab/lib/apt.sh in every VM (decision D21).
#
# Module 2 VMs pre-download the packages their labs need into apt's cache while cloud-init runs
# (vms/*-cache-cloud-init.yaml call devlab_apt_cache), so the .deb files are part of the `clean`
# snapshot.
# Setup scripts then install with devlab_apt_install: from that cache when it has everything,
# otherwise with a normal download. Learners who type `apt install nginx` also get the cached file.

# Lock timeout: on a VM's first boot, cloud-init or unattended-upgrades may still hold apt/dpkg.
DEVLAB_APT_OPTS=(-q -o DPkg::Lock::Timeout=300)

# devlab_apt_install [apt-get options] pkg...
# Installs from the local cache first (--no-download: no network at all); if a package is missing
# from the cache or the cache is older than the package lists, refreshes the lists and downloads.
devlab_apt_install() {
  local out
  if out=$(DEBIAN_FRONTEND=noninteractive \
    apt-get install -y "${DEVLAB_APT_OPTS[@]}" --no-download "$@" 2>&1); then
    echo "Installed from the local package cache."
    return 0
  fi
  # Usually a package missing from the cache; show apt's reason in case it is something else
  # (a typo, a held package, an interrupted dpkg).
  printf '%s\n' "$out" | tail -n 3
  echo "Could not install from the local package cache; trying the Ubuntu archive..."
  apt-get update "${DEVLAB_APT_OPTS[@]}"
  DEBIAN_FRONTEND=noninteractive apt-get install -y "${DEVLAB_APT_OPTS[@]}" "$@"
}

# devlab_apt_base pkg...
# For base-cloud-init.yaml: the packages of every VM. Most are in Ubuntu's image already;
# --no-upgrade leaves those alone. While Ubuntu publishes an update, some of its servers answer 404
# for a file that the list names (seen 2026-12-16 with vim), so it tries again with a fresh list.
devlab_apt_base() {
  local attempt
  for attempt in 1 2 3 4 5; do
    if apt-get update "${DEVLAB_APT_OPTS[@]}" &&
      DEBIAN_FRONTEND=noninteractive apt-get install -y "${DEVLAB_APT_OPTS[@]}" --no-upgrade "$@"; then
      echo "devlab: base packages ready"
      return 0
    fi
    echo "devlab: base packages failed (attempt $attempt of 5)" >&2
    [ "$attempt" -lt 5 ] || break
    sleep $((attempt * 15))
  done
  return 1
}

# devlab_apt_keep_debs: tells apt to keep downloaded .deb files (also used by docker.sh, D27).
devlab_apt_keep_debs() {
  cat > /etc/apt/apt.conf.d/90devlab-keep-debs <<'EOF'
// devlab (D21): keep .deb files in /var/cache/apt/archives after installing, so the packages
// pre-downloaded at VM creation stay available (`apt` deletes them by default).
APT::Keep-Downloaded-Packages "true";
Binary::apt::APT::Keep-Downloaded-Packages "true";
EOF
}

# devlab_apt_cache pkg...
# For cloud-init only: downloads the packages (and their dependencies and recommends, like a
# learner's `apt install` would get) into /var/cache/apt/archives without installing them, and
# tells apt to keep downloaded files. Retries, then fails, so a VM never silently lacks its cache.
devlab_apt_cache() {
  devlab_apt_keep_debs
  local attempt
  for attempt in 1 2 3; do
    if DEBIAN_FRONTEND=noninteractive \
      apt-get install -y "${DEVLAB_APT_OPTS[@]}" --download-only "$@"; then
      echo "devlab: package cache ready ($*)"
      return 0
    fi
    echo "devlab: pre-download failed (attempt $attempt of 3)" >&2
    [ "$attempt" -lt 3 ] || break
    # A first-boot unattended-upgrades run may hold the archives lock for a while.
    sleep $((attempt * 30))
    apt-get update "${DEVLAB_APT_OPTS[@]}" || true
  done
  echo "devlab: could not pre-download $* from the Ubuntu archive" >&2
  return 1
}
