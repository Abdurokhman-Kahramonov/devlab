#!/usr/bin/env bash
# Lab 2.11 check (the same script on web1, web2 and lb, in that order). On every machine: the
# settings sshd really uses (sshd -T), that the running sshd offers only key logins to a new
# connection, and that ufw is on with incoming traffic denied by default. Then what the firewalls
# let through, tried over the network:
#   web1 / web2: the other web server's go-hello (8080) is blocked; lb answers on 22 and 80, and
#                lb:80 still reaches both web servers. Each also starts a test service on port 9123
#                (a transient unit that stops by itself after 180 s) for lb to try.
#   lb:          go-hello on web1 and web2 answers lb; their SSH port answers lb; their test
#                service on 9123 does not (incoming is denied unless allowed).
# The check changes nothing else: no firewall rule, no sshd setting. (It runs over devlab's own
# SSH login as root with a key; when a change locks that out, devlab reports it instead.)
# shellcheck source=/dev/null
source /opt/devlab/lib/check.sh
export LC_ALL=C

ME=$(hostname)
PROBE=devlab-2-11-probe
PROBE_PORT=9123

# Tries a TCP connection to HOST PORT for at most 3 s: 0 when something answered.
# shellcheck disable=SC2016 # $1 and $2 belong to the inner bash
open_port() { timeout 3 bash -c 'exec 3<>"/dev/tcp/$1/$2"' _ "$1" "$2" 2>/dev/null; }
# The machine that answered go-hello on URL (web1, web2), or nothing.
hello_from() { curl -fs -m 3 "$1" 2>/dev/null | grep -o 'go-hello on web[12]' | head -n 1 | cut -d' ' -f3; }

# --- sshd ----------------------------------------------------------------------------------------
# The first line that sets KEY in the order sshd reads its files: the drop-ins (the Include at the
# top of sshd_config), then sshd_config itself. sshd keeps the first value it reads.
first_setter() {
  local f line
  for f in /etc/ssh/sshd_config.d/*.conf /etc/ssh/sshd_config; do
    [ -f "$f" ] || continue
    line=$(grep -niE "^[[:space:]]*$1[[:space:]]" "$f" | head -n 1)
    if [ -n "$line" ]; then
      echo "${f}:${line%%:*} (${line#*:})"
      return
    fi
  done
  echo "no file (sshd's built-in default)"
}
SSHD_LINE="sshd on $ME: no password logins, root only with a key, no X11 forwarding, at most 3 login tries, no keyboard-interactive (sshd -T)"
if ! SSHD_ERR=$(sshd -t 2>&1); then
  check "$SSHD_LINE" 'false'
  info "sshd -t finds an error in the sshd settings on $ME, so sshd -T can't show them. Fix it before you restart ssh, or sshd won't start again: ${SSHD_ERR%%$'\n'*}"
else
  T=$(sshd -T 2>/dev/null)
  val() { awk -v k="$1" '$1 == k { print $2; exit }' <<<"$T"; }
  WRONG=()
  [ "$(val passwordauthentication)" = no ] || WRONG+=("PasswordAuthentication=$(val passwordauthentication):PasswordAuthentication")
  [ "$(val permitrootlogin)" = without-password ] || WRONG+=("PermitRootLogin=$(val permitrootlogin):PermitRootLogin")
  [ "$(val x11forwarding)" = no ] || WRONG+=("X11Forwarding=$(val x11forwarding):X11Forwarding")
  TRIES=$(val maxauthtries)
  [[ $TRIES =~ ^[0-9]+$ ]] && [ "$TRIES" -le 3 ] || WRONG+=("MaxAuthTries=$TRIES:MaxAuthTries")
  [ "$(val kbdinteractiveauthentication)" = no ] || WRONG+=("KbdInteractiveAuthentication=$(val kbdinteractiveauthentication):KbdInteractiveAuthentication")
  check "$SSHD_LINE" "[ ${#WRONG[@]} = 0 ]"
  for w in "${WRONG[@]}"; do
    info "sshd uses ${w%%:*}; it is set first in $(first_setter "${w##*:}")"
  done
  if [ "$(val permitrootlogin)" = no ]; then
    info "PermitRootLogin no would lock devlab out at the next restart of ssh: devlab logs in as root with a key (prohibit-password keeps that and blocks root passwords)"
  fi
fi

# What the running sshd offers a new connection. (A changed file counts only after a restart or
# reload of ssh.)
METHODS=$(timeout 15 ssh -v -o BatchMode=yes -o PreferredAuthentications=none \
  -o StrictHostKeyChecking=no -o UserKnownHostsFile=/dev/null -o ConnectTimeout=5 \
  learner@127.0.0.1 true 2>&1 | tr -d '\r' | sed -n 's/.*Authentications that can continue: //p' | head -n 1)
KEY_ONLY=0
[ "$METHODS" = publickey ] && KEY_ONLY=1
check "the running sshd on $ME offers a new connection only key login (publickey)" "[ $KEY_ONLY = 1 ]"
if [ -z "$METHODS" ]; then
  info "devlab could not ask sshd on $ME which login methods it offers (ssh to 127.0.0.1 port 22 failed)"
elif [ "$METHODS" != publickey ]; then
  info "sshd on $ME still offers: $METHODS. After changing the files, restart it: sudo systemctl restart ssh"
fi

# --- ufw -----------------------------------------------------------------------------------------
UFW=$(ufw status verbose 2>/dev/null)
ACTIVE=0
grep -q '^Status: active' <<<"$UFW" && ACTIVE=1
DENY=0
grep -Eq '^Default: (deny|reject) \(incoming\)' <<<"$UFW" && DENY=1
check "ufw on $ME is active, starts at boot and denies incoming connections by default" \
  "[ $ACTIVE = 1 ] && [ $DENY = 1 ] && grep -q '^ENABLED=yes' /etc/ufw/ufw.conf"
if [ "$ACTIVE" = 0 ]; then
  info "ufw on $ME is not active (sudo ufw enable)"
elif [ "$DENY" = 0 ]; then
  info "ufw on $ME: $(grep '^Default:' <<<"$UFW")"
elif ! grep -q '^ENABLED=yes' /etc/ufw/ufw.conf; then
  info "ufw on $ME is active now, but won't start at boot (ENABLED=no in /etc/ufw/ufw.conf; sudo ufw enable sets it)"
fi
if grep -Eq '^22(/tcp)? +LIMIT' <<<"$UFW"; then
  info "ufw on $ME limits port 22 (6 new connections in 30 s, then blocked): devlab opens several SSH connections for one Check, so it may be locked out for a while. Use allow for 22 in this lab"
fi

# --- what gets through ---------------------------------------------------------------------------
case "$ME" in
  web1 | web2)
    OTHER=web1
    [ "$ME" = web1 ] && OTHER=web2
    # A test service for lb's check (incoming is denied by default): python's web server in a
    # transient unit that stops by itself. Always a new one, so its time counts from this check:
    # one left from an earlier click could stop before lb's check tries it. 180 s covers the
    # three checks one after another (at most 60 s each).
    systemctl stop "$PROBE.service" >/dev/null 2>&1
    systemctl reset-failed "$PROBE.service" >/dev/null 2>&1
    systemd-run --quiet --unit="$PROBE" -p DynamicUser=yes -p RuntimeMaxSec=180 \
      python3 -m http.server --bind 0.0.0.0 --directory /usr/share/doc/ufw "$PROBE_PORT" \
      >/dev/null 2>&1
    PROBE_UP=0
    for _ in $(seq 20); do
      if open_port 127.0.0.1 "$PROBE_PORT"; then
        PROBE_UP=1
        break
      fi
      sleep 0.3
    done
    [ "$PROBE_UP" = 1 ] ||
      info "devlab's test service on port $PROBE_PORT of $ME didn't start, so lb's port $PROBE_PORT line tells nothing about $ME (click Check again)"
    # (check runs its test in a new bash, so the results are worked out here first.)
    BLOCKED=1
    open_port "$OTHER" 8080 && BLOCKED=0
    check "from $ME, $OTHER's go-hello (port 8080) can't be reached (only lb may use it)" "[ $BLOCKED = 1 ]"
    LB_CLOSED=""
    for port in 22 80; do open_port lb "$port" || LB_CLOSED="$LB_CLOSED $port"; done
    check "from $ME, lb answers on ports 22 and 80" "[ -z '$LB_CLOSED' ]"
    [ -z "$LB_CLOSED" ] || info "from $ME, lb doesn't answer on port(s)$LB_CLOSED"
    if [[ $LB_CLOSED == *80* ]]; then
      check "from $ME, lb:80 still balances: both web1 and web2 answer through it (not checked: lb's port 80 doesn't answer)" 'false'
    else
      SEEN=""
      for _ in 1 2 3 4 5 6; do SEEN="$SEEN $(hello_from http://lb/)"; done
      BALANCED=0
      [[ $SEEN == *web1* && $SEEN == *web2* ]] && BALANCED=1
      check "from $ME, lb:80 still balances: both web1 and web2 answer through it" "[ $BALANCED = 1 ]"
      [ "$BALANCED" = 1 ] || info "answers through lb:$SEEN"
    fi
    # Rules that name an address for 8080 (from lb): is it lb's address now? Machines get new
    # addresses after a computer restart.
    LB_IPS=$(getent ahostsv4 lb | awk '{print $1}' | sort -u | tr '\n' ' ')
    # (The first address after ALLOW, before a "# comment" if the rule has one.)
    FROM=$(awk '$1 ~ /^8080(\/tcp)?$/ && $2 == "ALLOW" {
        for (i = 3; i <= NF && $i != "#"; i++) if ($i ~ /^[0-9.]+(\/[0-9]+)?$/) { print $i; break }
      }' <<<"$UFW" | grep -E '^[0-9.]+$' | sort -u | tr '\n' ' ')
    for ip in $FROM; do
      [[ " $LB_IPS" == *" $ip "* ]] ||
        info "ufw on $ME allows 8080 from $ip, but lb's address is now $LB_IPS(after a computer restart the machines get new addresses: update the rule)"
    done
    ;;
  lb)
    for web in web1 web2; do
      ANSWER=$(hello_from "http://$web:8080/")
      check "from lb, go-hello on $web answers on port 8080" "[ '$ANSWER' = $web ]"
    done
    SSH_CLOSED=""
    for web in web1 web2; do open_port "$web" 22 || SSH_CLOSED="$SSH_CLOSED $web"; done
    check "from lb, web1 and web2 answer on port 22 (SSH)" "[ -z '$SSH_CLOSED' ]"
    [ -z "$SSH_CLOSED" ] || info "from lb, port 22 doesn't answer on:$SSH_CLOSED"
    PROBE_OPEN=""
    for web in web1 web2; do open_port "$web" "$PROBE_PORT" && PROBE_OPEN="$PROBE_OPEN $web"; done
    check "from lb, a test service on port $PROBE_PORT of web1 and web2 can't be reached (incoming is denied unless allowed)" \
      "[ -z '$PROBE_OPEN' ]"
    [ -z "$PROBE_OPEN" ] || info "from lb, port $PROBE_PORT answers on:$PROBE_OPEN"
    ;;
esac
finish
