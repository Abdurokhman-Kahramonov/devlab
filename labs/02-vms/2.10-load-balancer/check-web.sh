#!/usr/bin/env bash
# Lab 2.10 check on web1 and on web2 (the same script): go-hello.service is enabled, running, and
# answers on this machine's network address. It only reads.
# shellcheck source=/dev/null
source /opt/devlab/lib/check.sh

ME=$(hostname)
# This machine's address on the lab network, the one lb uses (not 127.0.0.1).
MY_IP=$(ip -4 -o addr show scope global | awk '{print $4}' | cut -d/ -f1 | head -n 1)

check "go-hello.service on $ME is enabled (starts at boot) and running" \
  "test \"\$(systemctl is-enabled go-hello.service 2>/dev/null)\" = enabled \
    && systemctl is-active --quiet go-hello.service"
if [ "$(systemctl is-enabled go-hello.service 2>/dev/null)" != enabled ] \
  && systemctl is-active --quiet go-hello.service; then
  info "go-hello.service runs on $ME, but isn't enabled: after a reboot it would stay off"
fi
if [ -n "$MY_IP" ]; then
  check "go-hello on $ME answers on its network address ($MY_IP, port 8080)" \
    "curl -fs -m 5 http://$MY_IP:8080/ | grep -q '^Hello from go-hello on $ME'"
else
  check "go-hello on $ME answers on its network address (devlab could not find $ME's address)" 'false'
fi
finish
