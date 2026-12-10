#!/usr/bin/env bash
# Lab 2.11 (lb, web1 and web2: the same script). The starting point is lab 2.10 solved: go-hello
# runs on web1 and web2 (port 8080, every interface), and lb's nginx balances them on port 80 (the
# pieces are in vm-lib/apps.sh). On top of that, on every machine: a "legacy" sshd drop-in
# 10-legacy.conf that turns password and root password logins back on, and ufw switched off with
# no rules. Safe to run more than once.
set -euo pipefail
# shellcheck source=/dev/null
source /opt/devlab/lib/apt.sh
# shellcheck source=/dev/null
source /opt/devlab/lib/apps.sh

ME=$(hostname)
PROBE=devlab-2-11-probe

# --- firewall off, no rules ----------------------------------------------------------------------
systemctl stop "$PROBE.service" >/dev/null 2>&1 || true
systemctl reset-failed "$PROBE.service" >/dev/null 2>&1 || true
# (reset clears the rules but keeps the default policies: put back the ones a new VM has.)
ufw default deny incoming >/dev/null
ufw default allow outgoing >/dev/null
ufw --force reset >/dev/null
ufw status | grep -q 'Status: inactive'

# --- sshd: the cloud image's drop-ins plus the legacy one ----------------------------------------
# Start/Reset restore the clean snapshot first; this only matters when setup runs again on a VM
# where the learner already worked. A broken sshd config would lock devlab out at the restart, so
# it is tested first.
find /etc/ssh/sshd_config.d -maxdepth 1 -name '*.conf' \
  ! -name 50-cloud-init.conf ! -name 60-cloudimg-settings.conf -delete
install -m 644 files/10-legacy.conf /etc/ssh/sshd_config.d/10-legacy.conf
sshd -t
systemctl restart ssh

# --- lab 2.10, solved ----------------------------------------------------------------------------
case "$ME" in
  web1 | web2)
    echo "Installing go-hello..."
    devlab_install_go_hello /opt/go-hello
    devlab_go_hello_unit
    systemctl enable go-hello.service
    systemctl restart go-hello.service
    for _ in $(seq 30); do
      if curl -fs -m 2 http://127.0.0.1:8080/ | grep -q "^Hello from go-hello on $ME"; then
        echo "Lab ready on $ME: go-hello answers on port 8080; legacy sshd settings; ufw off."
        exit 0
      fi
      sleep 1
    done
    echo "go-hello does not answer on $ME:8080." >&2
    exit 1
    ;;
  lb)
    echo "Installing nginx..."
    devlab_apt_install nginx
    devlab_hello_lb_site
    # Both servers must answer through lb before the lab starts.
    seen=""
    for _ in $(seq 30); do
      seen="$seen $(curl -fs -m 3 http://127.0.0.1/ | grep -o 'go-hello on web[12]' || true)"
      if [[ $seen == *web1* ]] && [[ $seen == *web2* ]]; then
        echo "Lab ready on lb: nginx balances web1 and web2 on port 80; legacy sshd settings; ufw off."
        exit 0
      fi
      sleep 0.5
    done
    echo "lb does not reach both web1 and web2 (seen:$seen)." >&2
    exit 1
    ;;
  *)
    echo "setup.sh is for lb, web1 and web2, not $ME." >&2
    exit 1
    ;;
esac
