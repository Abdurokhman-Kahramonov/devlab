#!/usr/bin/env bash
# Lab 8.8: what its setup and check scripts on lb, web1 and db share. devlab copies files/ to every
# machine before setup, so the check finds this file next to itself. Only functions; run as root.
# The functions return non-zero by themselves, so they are safe in `if`, where `set -e` is off.

AUDIT_STATE=/var/lib/devlab/8.8-security-audit

# audit_root_key_login ADDRESS: 0 when sshd, with the files as they are now, would let devlab (root,
# with its key, from ADDRESS) and the terminal (learner, the same way) in after a restart. Strict on
# purpose: when it isn't sure, it says no. Nothing may restart sshd before this says yes, or devlab
# could lose its only way in. First the settings are read, then a second sshd tries them out.
audit_root_key_login() {
  local t user groups here
  AUDIT_METHODS="" AUDIT_PASSWORDS=no
  # This machine's own address, for rules such as Match LocalAddress.
  here=$(cut -d' ' -f3 <<<"${SSH_CONNECTION:-}")
  sshd -t >/dev/null 2>&1 || return 1
  for user in root learner; do
    t=$(sshd -T -C "user=$user,host=$1,addr=$1,laddr=${here:-127.0.0.1},lport=22" 2>/dev/null) || return 1
    if [ "$user" = root ]; then
      grep -qxE 'permitrootlogin (yes|without-password|prohibit-password)' <<<"$t" || return 1
    fi
    grep -qx 'pubkeyauthentication yes' <<<"$t" || return 1
    # Without PAM, sshd refuses accounts whose password is locked, also with a key: learner's is.
    grep -qx 'usepam yes' <<<"$t" || return 1
    # devlab comes over IPv4, and one fixed address may be another one after the next restart.
    # Only port 22: the trial below would open another one too.
    grep -qx 'listenaddress 0\.0\.0\.0:22' <<<"$t" || return 1
    ! grep '^listenaddress ' <<<"$t" | grep -qv ':22$' || return 1
    # With AuthenticationMethods publickey, sshd offers only keys, whatever the other two lines say.
    grep -qx 'authenticationmethods publickey' <<<"$t" ||
      ! grep -qxE '(password|kbdinteractive)authentication yes' <<<"$t" || AUDIT_PASSWORDS=yes
    grep -qE '^authorizedkeysfile (.* )?(%h/)?\.ssh/authorized_keys( |$)' <<<"$t" || return 1
    ! grep '^authenticationmethods ' <<<"$t" | grep -qvxE 'authenticationmethods (any|publickey)' || return 1
    # A login that opens no shell is no login.
    grep -qx 'forcecommand none' <<<"$t" || return 1
    grep -qx 'chrootdirectory none' <<<"$t" || return 1
    ! grep -qx 'maxsessions 0' <<<"$t" || return 1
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
  audit_trial_sshd
}

# audit_trial_sshd: starts a second sshd with the files as they are now, on a port that only this
# machine reaches, and asks it: would it take the keys of devlab (root) and the terminal (learner)?
# Sets AUDIT_METHODS to what it offers root and learner, for example "publickey publickey".
AUDIT_TRIAL_PORT=22122
audit_trial_sshd() {
  local pid user file type key asked result=0 work
  # One that an earlier, killed check has left would answer with the old settings.
  if [ -n "$(ss -Hltn "sport = :$AUDIT_TRIAL_PORT")" ]; then
    pkill -f "^(sshd: |timeout .*)?/usr/sbin/sshd -D -o ListenAddress=127\.0\.0\.1:$AUDIT_TRIAL_PORT "
    sleep 1
    [ -z "$(ss -Hltn "sport = :$AUDIT_TRIAL_PORT")" ] || return 1
  fi
  work=$(mktemp -d) || return 1
  install -d -m 755 /run/sshd
  # sshd listens on this address too, next to those in the files; their port 22 is taken, which is
  # fine. It ends by itself if this script is killed.
  timeout -k 1 100 /usr/sbin/sshd -D -o "ListenAddress=127.0.0.1:$AUDIT_TRIAL_PORT" -o PidFile=none >/dev/null 2>&1 &
  pid=$!
  for _ in $(seq 25); do
    AUDIT_METHODS=$(audit_login_methods root 127.0.0.1 "$AUDIT_TRIAL_PORT")
    [ -z "$AUDIT_METHODS" ] || break
    sleep 0.2
  done
  AUDIT_METHODS="$AUDIT_METHODS $(audit_login_methods learner 127.0.0.1 "$AUDIT_TRIAL_PORT")"
  for user in root learner; do
    asked=0
    while read -r file type key; do
      [[ "$file" = */.ssh/* ]] || continue
      if [ "$user" = root ]; then [[ "$file" = /root/* ]] || continue; else [[ "$file" = /home/learner/* ]] || continue; fi
      # devlab's key is of this type. (Multipass has an RSA key of its own there.)
      [ "$type" = ssh-ed25519 ] || continue
      asked=1
      echo "$type $key" >"$work/key.pub"
      [ "$(audit_offer "$user" "$work/key.pub" "$AUDIT_TRIAL_PORT")" = accepted ] || result=1
    done <"$AUDIT_STATE/keys"
    [ "$asked" = 1 ] || result=1
  done
  # Gone already? Then somebody else has answered.
  kill -0 "$pid" 2>/dev/null || result=1
  kill "$pid" 2>/dev/null
  wait "$pid" 2>/dev/null
  rm -rf "$work"
  return "$result"
}

# audit_login_methods USER ADDRESS [PORT]: the login methods that the running sshd at ADDRESS offers a new
# connection, for example "publickey,password". No key and no password is tried. Nothing if it can't
# be asked.
audit_login_methods() {
  local out
  out=$(timeout 15 ssh -F /dev/null -n -v -p "${3:-22}" -o BatchMode=yes -o PreferredAuthentications=none -o ConnectTimeout=5 \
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
  if ufw status 2>/dev/null | grep -qE '^(22|22/tcp|OpenSSH)( \(v6\))? .*LIMIT'; then
    info "$1's firewall limits SSH: after 6 connections in 30 seconds it shuts you, and devlab, out for a while"
  fi
}

# audit_offer USER PUBLIC_KEY_FILE [PORT]: would the sshd on this machine take this key? ssh offers the
# public half, and sshd says whether it would take it; for that the private half isn't needed (and
# devlab doesn't keep it). Prints accepted, refused, or unknown (sshd couldn't be asked).
audit_offer() {
  local out
  out=$(timeout 15 ssh -F /dev/null -n -v -p "${3:-22}" -o BatchMode=yes -o PreferredAuthentications=publickey \
    -o IdentitiesOnly=yes -o IdentityAgent=none -o "IdentityFile=$2" -o ConnectTimeout=5 \
    -o StrictHostKeyChecking=no -o UserKnownHostsFile=/dev/null "$1@127.0.0.1" true 2>&1) || true
  if grep -q 'Server accepts key' <<<"$out"; then
    echo accepted
  elif grep -q 'Offering public key' <<<"$out" && grep -q 'Permission denied' <<<"$out"; then
    echo refused
  else
    echo unknown
  fi
}

# audit_ssh_line NAME (db, web1): one line of the check: rule 3 on this machine, with the files as they
# are now. sshd itself isn't restarted here. Needs check.sh.
audit_ssh_line() {
  local ip=${SSH_CONNECTION%% *} safe=0 ok=0
  audit_root_key_login "${ip:-127.0.0.1}" && safe=1
  [ "$safe" = 1 ] && [ "$AUDIT_METHODS $AUDIT_PASSWORDS" = "publickey publickey no" ] && ok=1
  check "$1: also after a restart, SSH lets devlab (root) and your terminal (learner) in with their keys, and nobody with a password" \
    "[ $ok = 1 ]"
  if [ "$safe" = 0 ]; then
    info "with the sshd settings on $1 (sudo sshd -T), devlab or your terminal could be locked out at the next restart. PermitRootLogin has to stay prohibit-password"
  elif [ "$ok" = 0 ]; then
    info "sshd on $1 would take more than a key: $AUDIT_METHODS (sudo sshd -T; also look for Match)"
  fi
}
