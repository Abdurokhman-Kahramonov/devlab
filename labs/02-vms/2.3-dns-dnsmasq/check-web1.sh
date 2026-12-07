#!/usr/bin/env bash
# Lab 2.3 check on web1. Commands are single-quoted on purpose (they run later, in check()).
# shellcheck disable=SC2016
# shellcheck source=/dev/null
source /opt/devlab/lib/check.sh

# web1's own address on the lab network (from the interface, the real thing).
WEB1_IP=$(ip -4 -o addr show scope global | awk '{print $4}' | cut -d/ -f1 | head -n 1)
# lb's address as devlab wrote it into its block of /etc/hosts at Start.
LB_IP=$(sed -n '/^# BEGIN devlab$/,/^# END devlab$/p' /etc/hosts |
  awk '$2 == "lb" {print $1; exit}')
export WEB1_IP LB_IP

# The IPv4 addresses a name has, the way programs look it up (getent uses /etc/nsswitch.conf, like
# curl and ssh do), one per line, sorted.
addresses() { getent ahostsv4 "$1" | awk '{print $1}' | sort -u; }
export -f addresses

# The names must come from lb's DNS, not from lines added to web1's own /etc/hosts.
HOSTS_FILE_NAMES=$(grep -v '^[[:space:]]*#' /etc/hosts | grep -i 'lab\.internal' || true)
export HOSTS_FILE_NAMES
if [ -n "$HOSTS_FILE_NAMES" ]; then
  info "web1's /etc/hosts lists lab.internal names; they must come from lb's DNS server instead"
fi

if [ -n "$WEB1_IP" ]; then
  check "web1.lab.internal resolves on web1 to web1's address ($WEB1_IP), through lb's DNS" \
    'test -z "$HOSTS_FILE_NAMES" && test "$(addresses web1.lab.internal)" = "$WEB1_IP"'
else
  check "web1.lab.internal resolves on web1 (devlab could not find web1's address)" 'false'
fi
if [ -n "$LB_IP" ]; then
  check "shop.lab.internal resolves on web1 to lb's address ($LB_IP), through lb's DNS" \
    'test -z "$HOSTS_FILE_NAMES" && test "$(addresses shop.lab.internal)" = "$LB_IP"'
else
  check "shop.lab.internal resolves on web1 (devlab could not find lb in web1's /etc/hosts block)" \
    'false'
fi
check "http://shop.lab.internal/ opened on web1 shows lb's page" \
  'curl -fs -m 5 http://shop.lab.internal/ | grep -q "lb: the front door"'
finish
