#!/usr/bin/env bash
# Lab 2.3: puts a VM's name resolution back the way Ubuntu ships it, sourced by both setup scripts.
# Start/Reset restore the clean snapshot first, so this only matters when setup runs again on a VM
# the learner already changed.

# systemd-resolved as installed: no drop-ins, every setting in resolved.conf commented out (as in the
# package), /etc/resolv.conf pointing at its stub on 127.0.0.53.
devlab_reset_resolver() {
  rm -f /etc/systemd/resolved.conf.d/*.conf
  sed -i -E 's/^[[:space:]]*([A-Za-z]+[[:space:]]*=)/#\1/' /etc/systemd/resolved.conf
  ln -sfn ../run/systemd/resolve/stub-resolv.conf /etc/resolv.conf
  systemctl unmask systemd-resolved >/dev/null 2>&1 || true
  systemctl enable systemd-resolved
  systemctl restart systemd-resolved
  resolvectl flush-caches || true
}

# /etc/hosts without lab.internal names or a "shop" alias added by hand. devlab's own block (between
# "# BEGIN devlab" and "# END devlab") stays as the engine wrote it.
devlab_reset_hosts_file() {
  awk '
    /^# BEGIN devlab$/ { inblock = 1 }
    inblock { print; if ($0 ~ /^# END devlab$/) inblock = 0; next }
    /^[[:space:]]*#/ { print; next }
    tolower($0) ~ /lab\.internal/ { next }
    $0 ~ /[[:space:]]shop([[:space:]]|$)/ { next }
    { print }
  ' /etc/hosts >/etc/hosts.devlab-tmp
  cat /etc/hosts.devlab-tmp >/etc/hosts
  rm -f /etc/hosts.devlab-tmp
}
