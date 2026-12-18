#!/usr/bin/env bash
# devlab helper for scripts that send traffic to another lab VM by name (Module 8: scans, failed
# logins, probes; D63), installed at /opt/devlab/lib/peer.sh.
#
# devlab writes the lab VMs' addresses into /etc/hosts at Start (HostsFileSync), not at Check. After a
# VM or the computer restarts, a VM can get a new address, and the old one may then belong to another
# VM, or, after the network changed, lead through the computer to some other network. So such
# scripts resolve the name once with devlab_peer_ip and send everything to that address only.
#
#   devlab_peer_ip NAME [PORT]   prints NAME's IPv4 address from /etc/hosts when it is a direct
#                                neighbour on this machine's network (no gateway in between, not the
#                                gateway, not this machine itself) and answers on TCP PORT (default
#                                22) within 3 s. Otherwise prints on stderr, for the learner, why
#                                not and what to do, and returns 1.
#   DEVLAB_PEER_HINT             the "what to do" for a stale address, for callers' own messages.

# shellcheck disable=SC2034 # used by the scripts that source this file
DEVLAB_PEER_HINT="the machines may have new addresses after a restart: click Start machines (it keeps your work and updates the addresses), then Check again"

devlab_peer_ip() {
  local name=$1 port=${2:-22} addr gw route here
  # Only /etc/hosts (-s files): that is what devlab writes; a DNS answer for a lab name is no lab VM.
  addr=$(getent -s files ahostsv4 "$name" 2>/dev/null | awk 'NR == 1 {print $1}')
  if [ -z "$addr" ]; then
    echo "there is no address for $name in /etc/hosts: $DEVLAB_PEER_HINT" >&2
    return 1
  fi
  gw=$(ip -4 route show default 2>/dev/null | awk '{print $3; exit}')
  route=$(ip -4 route get "$addr" 2>/dev/null | head -n 1)
  if [ "$addr" = "$gw" ] || [ -z "$route" ] || [[ $route == local* ]] || [[ $route == *" via "* ]]; then
    echo "$name's address in /etc/hosts ($addr) is not a machine next to this one: $DEVLAB_PEER_HINT" >&2
    return 1
  fi
  # shellcheck disable=SC2016 # $1/$2 expand in the inner bash, on purpose
  if ! timeout 3 bash -c 'exec 3<>"/dev/tcp/$1/$2"' _ "$addr" "$port" 2>/dev/null; then
    here=$(hostname 2>/dev/null)
    here=${here#devlab-}
    echo "$name's address in /etc/hosts ($addr) doesn't answer on port $port from ${here:-this machine}: a firewall may block SSH from here (the check needs it; allow 22 from the other lab machines), or the machines have new addresses after a restart: click Start machines (it keeps your work and updates the addresses), then Check again" >&2
    return 1
  fi
  echo "$addr"
}
