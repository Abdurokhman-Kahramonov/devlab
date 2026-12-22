#!/usr/bin/env bash
# Lab 8.8: what its setup and check scripts on lb, web1 and db share. devlab copies files/ to every
# machine before setup, so the check finds this file next to itself. Only functions; run as root.
# The functions return non-zero by themselves, so they are safe in `if`, where `set -e` is off.

AUDIT_STATE=/var/lib/devlab/8.8-security-audit

# audit_root_key_login ADDRESS: 0 when sshd, with the files as they are now, would let devlab (root,
# with its key, from ADDRESS) and the terminal (learner, the same way) in after a restart. Strict on
# purpose: when it isn't sure, it says no. Nothing may restart sshd before this says yes, or devlab
# could lose its only way in.
audit_root_key_login() {
  local t user groups
  sshd -t >/dev/null 2>&1 || return 1
  for user in root learner; do
    t=$(sshd -T -C "user=$user,host=$1,addr=$1" 2>/dev/null) || return 1
    if [ "$user" = root ]; then
      grep -qxE 'permitrootlogin (yes|without-password|prohibit-password)' <<<"$t" || return 1
    fi
    grep -qx 'pubkeyauthentication yes' <<<"$t" || return 1
    # Without PAM, sshd refuses accounts whose password is locked, also with a key: learner's is.
    grep -qx 'usepam yes' <<<"$t" || return 1
    # devlab comes over IPv4, and one fixed address may be another one after the next restart.
    grep -qx 'listenaddress 0\.0\.0\.0:22' <<<"$t" || return 1
    grep -qE '^authorizedkeysfile (.* )?(%h/)?\.ssh/authorized_keys( |$)' <<<"$t" || return 1
    ! grep '^authenticationmethods ' <<<"$t" | grep -qvxE 'authenticationmethods (any|publickey)' || return 1
    groups=$(id -nG "$user" | tr ' ' '|')
    ! grep -qE "^deny(users|groups) .*[*?!]" <<<"$t" || return 1
    ! grep -qE "^denyusers (.* )?$user(@| |\$)" <<<"$t" || return 1
    ! grep -qE "^denygroups (.* )?($groups)( |\$)" <<<"$t" || return 1
    if grep -q '^allowusers ' <<<"$t"; then
      grep -qxE "allowusers ($user|\*)" <<<"$t" || return 1
    fi
    if grep -q '^allowgroups ' <<<"$t"; then
      grep -qxE "allowgroups ($groups|\*)" <<<"$t" || return 1
    fi
  done
}

# audit_login_methods USER ADDRESS: the login methods that the running sshd at ADDRESS offers a new
# connection, for example "publickey,password". No key and no password is tried. Nothing if it can't
# be asked.
audit_login_methods() {
  local out
  out=$(timeout 15 ssh -F /dev/null -n -v -o BatchMode=yes -o PreferredAuthentications=none -o ConnectTimeout=5 \
    -o StrictHostKeyChecking=no -o UserKnownHostsFile=/dev/null "$1@$2" true 2>&1) || true
  tr -d '\r' <<<"$out" | sed -n 's/.*Authentications that can continue: //p' | head -n 1
}

# The public keys that belong here: who may log in as root and learner, and the machine's own.
audit_key_files=(/root/.ssh/authorized_keys /home/learner/.ssh/authorized_keys)

# audit_keys FILE: "type key" of each public key in FILE, without options and comments.
audit_keys() {
  grep -v '^[[:space:]]*#' "$1" 2>/dev/null | grep -oE '(ssh|ecdsa|sk-ssh|sk-ecdsa)-[A-Za-z0-9@.-]+ +AAAA[A-Za-z0-9+/=]+' || true
}

# audit_note_keys: remembers them (before setup adds anything).
audit_note_keys() {
  local f k
  for f in "${audit_key_files[@]}" /etc/ssh/ssh_host_*_key.pub; do
    while read -r k; do
      [ -z "$k" ] || echo "$f $k"
    done < <(audit_keys "$f")
  done >"$AUDIT_STATE/keys"
  chmod 600 "$AUDIT_STATE/keys"
  grep -q '^/root/' "$AUDIT_STATE/keys"
}

# audit_keep_line NAME: one line of the check: the login keys and the sudo right that belong here
# are still there. Needs check.sh.
audit_keep_line() {
  local f k missing="" sudo_ok=0 ok=0
  while read -r f k; do
    audit_keys "$f" | grep -qxF -- "$k" || missing="$missing $f"
  done <"$AUDIT_STATE/keys"
  runuser -u learner -- sudo -n true >/dev/null 2>&1 && sudo_ok=1
  [ -s "$AUDIT_STATE/keys" ] && [ -z "$missing" ] && [ "$sudo_ok" = 1 ] && ok=1
  check "$1: what is there on purpose is still there (the public keys of devlab, learner and the machine; learner's sudo)" \
    "[ $ok = 1 ]"
  [ -z "$missing" ] || info "a public key that belongs there is gone from:$(tr ' ' '\n' <<<"$missing" | sort -u | xargs printf ' %s')"
  [ "$sudo_ok" = 1 ] || info "learner can't use sudo without a password any more"
}

# audit_stranger (web1): does the running sshd accept the planted key for root? ssh offers the public
# half, and sshd says whether it would take it; for that the private half isn't needed (and devlab
# doesn't keep it). Prints accepted, refused, or unknown (sshd couldn't be asked).
audit_stranger() {
  local out
  out=$(timeout 15 ssh -F /dev/null -n -v -o BatchMode=yes -o PreferredAuthentications=publickey \
    -o IdentitiesOnly=yes -o IdentityAgent=none -o "IdentityFile=$AUDIT_STATE/stranger.pub" -o ConnectTimeout=5 \
    -o StrictHostKeyChecking=no -o UserKnownHostsFile=/dev/null root@127.0.0.1 true 2>&1) || true
  if grep -q 'Server accepts key' <<<"$out"; then
    echo accepted
  elif grep -q 'Offering public key' <<<"$out" && grep -q 'Permission denied' <<<"$out"; then
    echo refused
  else
    echo unknown
  fi
}
