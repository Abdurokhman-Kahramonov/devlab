#!/usr/bin/env bash
# Lab 8.8 check on lb (after db). It restarts sshd and nginx, so only what is on disk counts; sshd
# only when its files are right and still let devlab in, because a mistake there would lock devlab
# out for good. Then it is an attacker inside the network: it scans db, and only when the address is
# db's today (devlab_peer_ip). web1's part, which comes next, attacks lb. Nothing is changed. Check
# can be clicked again.
# shellcheck source=/dev/null
source /opt/devlab/lib/check.sh
# shellcheck source=/dev/null
source /opt/devlab/lib/peer.sh
# shellcheck source=/dev/null
if ! source files/audit-lib.sh 2>/dev/null || [ ! -s "$AUDIT_STATE/keys" ]; then
  check "devlab's notes from setup are on lb (click Reset to make them again)" 'false'
  finish
fi
systemctl daemon-reload

# --- sshd -----------------------------------------------------------------------------------------
DEVLAB_IP=${SSH_CONNECTION%% *}
SAFE=0
audit_root_key_login "${DEVLAB_IP:-127.0.0.1}" && SAFE=1
if [ "$SAFE" = 1 ]; then
  systemctl restart ssh >/dev/null 2>&1
  for _ in $(seq 10); do
    [ -z "$(audit_login_methods learner 127.0.0.1)" ] || break
    sleep 1
  done
fi
check "sshd's settings on lb have no error and still let devlab (root) and your terminal (learner) in with their keys after a restart" "[ $SAFE = 1 ]"
if [ "$SAFE" = 0 ]; then
  if ERR=$(sshd -t 2>&1); then
    info "with these settings devlab or your terminal could be locked out at the next restart of sshd, so the check didn't restart it. Look at PermitRootLogin (prohibit-password is right here), PubkeyAuthentication, UsePAM (yes), ForceCommand, PubkeyAcceptedAlgorithms, AllowUsers, DenyUsers, Port, ListenAddress and AddressFamily: sudo sshd -T"
  else
    info "don't restart ssh before this is repaired. sudo sshd -t says: ${ERR%%$'\n'*}"
  fi
fi

# web1 asks lb's running sshd from its own address. A Match block may allow passwords for others only.
NO_PASSWORDS=0
[ "$SAFE" = 1 ] && [ "$AUDIT_PASSWORDS" = no ] && NO_PASSWORDS=1
check "lb: from your computer's address, nobody logs in with a password either" "[ $NO_PASSWORDS = 1 ]"
if [ "$SAFE" = 1 ] && [ "$NO_PASSWORDS" = 0 ]; then
  info "lb's sshd takes passwords from there: sudo sshd -T. (If it says no, a Match block allows it for some addresses.)"
fi

# --- nginx ----------------------------------------------------------------------------------------
NGINX=0
if nginx -t >/dev/null 2>&1 && systemctl is-active --quiet nginx; then
  systemctl restart nginx >/dev/null 2>&1
  systemctl is-active --quiet nginx && [ "$(systemctl is-enabled nginx 2>/dev/null)" = enabled ] && NGINX=1
fi
check "nginx on lb runs, starts at boot, and its configuration has no error (the check restarted it)" "[ $NGINX = 1 ]"
[ "$NGINX" = 1 ] || info "sudo nginx -t and systemctl status nginx say more"

# --- db, seen by its neighbour ---------------------------------------------------------------------
LINE="from lb, only port 22 (SSH) of db is open: PostgreSQL is for web1 alone, and doesn't even answer others"
if ! DB=$(devlab_peer_ip db 2>&1); then
  check "$LINE (not checked: lb doesn't find db)" 'false'
  info "Nothing was scanned. $DB"
else
  SCAN=$(nmap -Pn -n -p- -T4 --min-rate 3000 --max-retries 1 --open -oG - "$DB" 2>/dev/null |
    grep -o '[0-9]*/open/tcp' | cut -d/ -f1 | sort -n | xargs)
  # One lost packet of the scan must not hide PostgreSQL.
  # shellcheck disable=SC2016 # $1 expands in the inner bash, on purpose
  if timeout 3 bash -c 'exec 3<>"/dev/tcp/$1/5432"' _ "$DB" 2>/dev/null && [[ " $SCAN " != *' 5432 '* ]]; then
    SCAN="$SCAN 5432"
  fi
  OTHERS=$(tr ' ' '\n' <<<"$SCAN" | grep -vxE '22|' | xargs)
  CLOSED=0
  [ -n "$SCAN" ] && [ -z "$OTHERS" ] && CLOSED=1
  check "$LINE" "[ $CLOSED = 1 ]"
  if [ -z "$SCAN" ]; then
    info "nmap found nothing at all (is nmap still installed on lb?)"
  elif [ -n "$OTHERS" ]; then
    info "open for lb on db: $OTHERS"
    [[ " $OTHERS " != *' 5432 '* ]] ||
      info "pg_hba.conf only decides who may log in. Whoever can open the port can still talk to PostgreSQL: that is the firewall's job"
  fi
fi

# --- there on purpose, and the report --------------------------------------------------------------
audit_keep_line lb
REPORT=/home/learner/audit.md
WRITTEN=0
grep -q '[[:alnum:]]' "$REPORT" 2>/dev/null && WRITTEN=1
# shellcheck disable=SC2088 # a message, not a path
check "~/audit.md on lb has your report" "[ $WRITTEN = 1 ]"
[ "$WRITTEN" = 0 ] || info "the report has $(grep -c '[[:alnum:]]' "$REPORT") lines. devlab doesn't read it: does it name all six findings, each with its risk and its fix?"
finish
