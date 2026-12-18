#!/usr/bin/env bash
# Lab 8.2 check on lb: the outside view of web1. A full TCP scan with nmap, go-hello on 8080, and
# three failed SSH logins as a user that doesn't exist (no password is tried: lb has no key for
# web1). With at most 3 tries, fail2ban on web1 then blocks lb's SSH. check-web1-ban.sh, which runs
# next, reads the ban and lifts it. Everything goes to one address, and only when it is web1's today
# (devlab_peer_ip): after a restart, the old address may belong to another machine. Check can be
# clicked again (part 1 on web1 lifts a ban left by an interrupted check).
# shellcheck source=/dev/null
source /opt/devlab/lib/check.sh
# shellcheck source=/dev/null
source /opt/devlab/lib/peer.sh

# On success devlab_peer_ip prints only the address, on failure only the reason.
if ! WEB1=$(devlab_peer_ip web1 2>&1); then
  check "devlab knows where web1 is (its address in /etc/hosts is a machine next to lb that answers on port 22)" 'false'
  info "$WEB1: $DEVLAB_PEER_HINT. Nothing was scanned"
  finish
fi
# reaches <port>: a TCP connection to web1 opens within 3 s.
# shellcheck disable=SC2016 # $1/$2 expand in the inner bash, on purpose
reaches() { timeout 3 bash -c 'exec 3<>"/dev/tcp/$1/$2"' _ "$WEB1" "$1" 2>/dev/null; }

# --- the scan -------------------------------------------------------------------------------------
# Open ports other than 22 and 8080. (Whether 22 and 8080 answer is tested on its own: one lost
# probe of the scan must not fail the line.)
OPEN=$(nmap -Pn -n -p- -T4 --min-rate 3000 --max-retries 1 --open -oG - "$WEB1" 2>/dev/null |
  grep -o '[0-9]*/open/tcp' | cut -d/ -f1 | sort -n | xargs)
OTHERS=$(tr ' ' '\n' <<<"$OPEN" | grep -cvxE '22|8080|')
SCANNED=0
[ -n "$OPEN" ] && SCANNED=1
check "from lb, a scan of all 65535 TCP ports of web1 finds no open port but 22 (SSH) and 8080 (go-hello)" \
  "[ $SCANNED = 1 ] && [ $OTHERS = 0 ]"
if [ "$SCANNED" = 0 ]; then
  info "nmap found no open port on web1 (is nmap installed on lb?)"
elif [ "$OTHERS" != 0 ]; then
  info "nmap found ${OTHERS} other open port(s). Scan web1 from lb yourself to see them"
fi
HELLO=0
curl -fs -m 5 "http://$WEB1:8080/" >/dev/null 2>&1 && HELLO=1
check "from lb, go-hello on web1 answers on port 8080" "[ $HELLO = 1 ]"

# --- three failed logins --------------------------------------------------------------------------
if ! reaches 22; then
  check "after 3 failed SSH logins from lb, web1 blocks lb's SSH within 30 s (fail2ban: at most 3 tries)" 'false'
  info "web1's port 22 doesn't answer lb even before the test (a firewall, or a ban the first part of the check couldn't lift)"
  finish
fi
for i in 1 2 3; do
  ssh -n -o BatchMode=yes -o ConnectTimeout=5 -o StrictHostKeyChecking=no -o UserKnownHostsFile=/dev/null \
    -o PreferredAuthentications=publickey -o IdentitiesOnly=yes -o IdentityFile=/dev/null \
    "devlab-check-$i-$RANDOM@$WEB1" true >/dev/null 2>&1
done
BANNED=0
for _ in $(seq 30); do
  if ! reaches 22; then
    BANNED=1
    break
  fi
  sleep 1
done
check "after 3 failed SSH logins from lb, web1 blocks lb's SSH within 30 s (fail2ban: at most 3 tries)" "[ $BANNED = 1 ]"
[ "$BANNED" = 1 ] || info "web1 still lets lb connect after 3 failed logins: is fail2ban on, with maxretry 3 or less? (Ubuntu's default is 5)"
finish
