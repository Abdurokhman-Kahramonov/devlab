#!/usr/bin/env bash
# Lab 8.2 check on lb: the outside view of web1. A full TCP scan with nmap, go-hello on 8080, and
# three failed SSH logins as a user that doesn't exist (no password is tried: lb has no key for
# web1). With at most 3 tries, fail2ban on web1 then blocks lb's SSH. check-web1-ban.sh, which runs
# next, reads the ban and lifts it. Check can be clicked again (part 1 on web1 lifts a ban left
# by an interrupted check).
# Commands for check() and bash -c are single-quoted on purpose: they expand later (SC2016).
# shellcheck disable=SC2016
# shellcheck source=/dev/null
source /opt/devlab/lib/check.sh

# reaches <port>: a TCP connection to web1 opens within 3 s.
reaches() { timeout 3 bash -c 'exec 3<>"/dev/tcp/web1/$1"' _ "$1" 2>/dev/null; }

# --- the scan -------------------------------------------------------------------------------------
OPEN=$(nmap -Pn -n -p- -T4 --min-rate 3000 --max-retries 1 --open -oG - web1 2>/dev/null | grep -o '[0-9]*/open/tcp' | cut -d/ -f1 | sort -n | xargs)
check "from lb, a scan of all 65535 TCP ports of web1 finds only 22 (SSH) and 8080 (go-hello)" \
  "[ '$OPEN' = '22 8080' ]"
OTHERS=$(tr ' ' '\n' <<<"$OPEN" | grep -cvxE '22|8080|')
if [ -z "$OPEN" ]; then
  info "nmap found no open port on web1 (is nmap installed on lb?)"
elif [ "$OPEN" != "22 8080" ]; then
  info "nmap found ${OTHERS} other open port(s). Scan web1 from lb yourself to see them"
fi
check "from lb, go-hello on web1 answers on port 8080" 'curl -fs -m 5 http://web1:8080/ >/dev/null'

# --- three failed logins --------------------------------------------------------------------------
if ! reaches 22; then
  check "after 3 failed SSH logins from lb, web1 blocks lb's SSH within 30 s (fail2ban: at most 3 tries)" 'false'
  info "web1's port 22 doesn't answer lb even before the test (a firewall, or a ban the first part of the check couldn't lift)"
  finish
fi
for i in 1 2 3; do
  ssh -n -o BatchMode=yes -o ConnectTimeout=5 -o StrictHostKeyChecking=no -o UserKnownHostsFile=/dev/null \
    -o PreferredAuthentications=publickey -o IdentitiesOnly=yes -o IdentityFile=/dev/null \
    "devlab-check-$i-$RANDOM@web1" true >/dev/null 2>&1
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
