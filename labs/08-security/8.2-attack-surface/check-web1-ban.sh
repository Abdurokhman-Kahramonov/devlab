#!/usr/bin/env bash
# Lab 8.2 check on web1, part 2 (after lb's failed logins): how long fail2ban bans lb, read from the
# ban itself; then the ban is lifted (also in a trap), so lb can reach web1 again. Check can be
# clicked again.
# shellcheck source=/dev/null
source /opt/devlab/lib/check.sh

LB_IP=$(getent ahostsv4 lb | awk 'NR == 1 {print $1}')
unban() { [ -z "$LB_IP" ] || fail2ban-client set sshd unbanip "$LB_IP" >/dev/null 2>&1; }
trap unban EXIT

# "<ip> \t<start> + <seconds> = <end>" per banned address.
BAN=$(fail2ban-client get sshd banip --with-time 2>/dev/null | awk -v ip="$LB_IP" '$1 == ip')
SECS=$(sed -n 's/.* + \(-\?[0-9]\+\) = .*/\1/p' <<<"$BAN" | head -n 1)
if [ -z "$BAN" ]; then
  check "fail2ban bans for at least 1 hour (not checked: lb was not banned)" 'false'
  BANTIME=$(fail2ban-client get sshd bantime 2>/dev/null)
  [ -z "$BANTIME" ] || info "the sshd jail's bantime is $BANTIME s"
else
  LONG=0
  { [ "$SECS" = -1 ] || { [[ $SECS =~ ^[0-9]+$ ]] && [ "$SECS" -ge 3600 ]; }; } && LONG=1
  check "fail2ban bans for at least 1 hour (lb's ban lasts ${SECS:-?} s)" "[ $LONG = 1 ]"
fi
unban
if fail2ban-client get sshd banip 2>/dev/null | grep -qwF "$LB_IP"; then
  info "devlab could not lift lb's ban (sudo fail2ban-client set sshd unbanip $LB_IP)"
fi
finish
