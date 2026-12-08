#!/usr/bin/env bash
# Lab 2.10 check on lb. Everything is judged from real requests to lb's own address, the way a
# visitor's browser asks (the body names the machine that answered: "Hello from go-hello on web1"):
#   1. 20 requests: all answered by go-hello, by both web1 and web2;
#   2. lb's firewall refuses lb -> web1 (iptables REJECT): 10 of 10 still answered (by web2);
#   3. the block lifted: web1 gets requests again within 30 s (nginx stops avoiding it);
#   4. lb's firewall silently drops lb -> web1 (iptables DROP): 10 of 10 answered, each in < 3 s.
# The rules carry a comment and are removed by the EXIT trap, which also waits until web1 gets
# requests again, so the next Check starts the same way.
# shellcheck source=/dev/null
source /opt/devlab/lib/check.sh
export LC_ALL=C

TAG=devlab-2.10-check
# lb's address on the lab network (the "Open site" button uses it), not 127.0.0.1.
LB_IP=$(ip -4 -o addr show scope global | awk '{print $4}' | cut -d/ -f1 | head -n 1)
# web1's addresses as nginx finds the name: devlab's block in /etc/hosts.
WEB1_IPS=$(getent ahostsv4 web1 | awk '{print $1}' | sort -u | tr '\n' ' ')
WORK=$(mktemp -d)
ASK_HOST=""

# --- requests ------------------------------------------------------------------------------------
# One request to lb's own address. Prints "WHO SECONDS": WHO is web1 or web2 (go-hello answered),
# stock (nginx's stock page), no-answer (nothing within LIMIT seconds) or http-CODE.
ask() {
  local limit=${1:-5} out code took who head=()
  [ -z "$ASK_HOST" ] || head=(-H "Host: $ASK_HOST")
  rm -f "$WORK/body"
  out=$(curl -s -o "$WORK/body" -m "$limit" "${head[@]}" -w '%{http_code} %{time_total}' \
    "http://$LB_IP/" 2>/dev/null)
  code=${out%% *}
  took=${out##* }
  if [ "$code" = 200 ] && grep -q '^Hello from go-hello on web1' "$WORK/body" 2>/dev/null; then
    who=web1
  elif [ "$code" = 200 ] && grep -q '^Hello from go-hello on web2' "$WORK/body" 2>/dev/null; then
    who=web2
  elif grep -q 'Welcome to nginx' "$WORK/body" 2>/dev/null; then
    who=stock
  elif [ -z "$code" ] || [ "$code" = 000 ]; then
    who=no-answer
  else
    who=http-$code
  fi
  printf '%s %.2f\n' "$who" "${took:-0}"
}
# round N LIMIT: N requests in a row; stops early after 3 that got no answer or took 3 s or more. Sets
# N_WEB1, N_WEB2, N_OTHER, N_SENT, SLOW (how many took >= 3 s), TIMES and OTHERS (for INFO lines).
round() {
  local n=$1 limit=$2 i who took bad=0
  N_WEB1=0
  N_WEB2=0
  N_OTHER=0
  N_SENT=0
  SLOW=0
  TIMES=""
  OTHERS=""
  for ((i = 0; i < n; i++)); do
    read -r who took <<<"$(ask "$limit")"
    N_SENT=$((N_SENT + 1))
    TIMES="$TIMES $took"
    case "$who" in
      web1) N_WEB1=$((N_WEB1 + 1)) ;;
      web2) N_WEB2=$((N_WEB2 + 1)) ;;
      *)
        N_OTHER=$((N_OTHER + 1))
        OTHERS="$OTHERS $who"
        ;;
    esac
    if awk -v t="$took" 'BEGIN { exit !(t >= 3) }'; then SLOW=$((SLOW + 1)); fi
    # Only requests that cost time count towards stopping early.
    if [ "$who" = no-answer ] || awk -v t="$took" 'BEGIN { exit !(t >= 3) }'; then
      bad=$((bad + 1))
    fi
    [ "$bad" -lt 3 ] || break
  done
}
# wait_for WHO SECONDS: asks every half second until WHO answers.
wait_for() {
  local deadline=$((SECONDS + $2)) who
  while [ "$SECONDS" -lt "$deadline" ]; do
    read -r who _ <<<"$(ask 3)"
    [ "$who" = "$1" ] && return 0
    sleep 0.5
  done
  return 1
}
direct() { curl -fs -m 3 "http://$1:8080/" 2>/dev/null | grep -q "^Hello from go-hello on $1"; }

# --- the firewall rules and the trap -------------------------------------------------------------
add_block() {
  local ip
  for ip in $WEB1_IPS; do
    if [ "$1" = REJECT ]; then
      iptables -w 5 -I OUTPUT 1 -d "$ip" -p tcp -m comment --comment "$TAG" \
        -j REJECT --reject-with tcp-reset
    else
      iptables -w 5 -I OUTPUT 1 -d "$ip" -p tcp -m comment --comment "$TAG" -j DROP
    fi
  done
}
# Deletes the check's rules by their number (iptables -L shows the comment as /* TAG */). Not by
# re-reading `iptables -S`: it prints the comment in quotes, which then don't match on -D.
remove_blocks() {
  local num
  for _ in $(seq 20); do
    num=$(iptables -w 5 -L OUTPUT -n --line-numbers 2>/dev/null |
      awk -v tag="/* $TAG */" 'index($0, tag) { print $1; exit }')
    [ -n "$num" ] || return 0
    iptables -w 5 -D OUTPUT "$num" || return 1
  done
}
BLOCKED=0
cleanup() {
  remove_blocks
  # nginx marked web1 as failed; wait until it gets requests again, so a second Check starts with
  # both servers in use, as this one did.
  if [ "$BLOCKED" = 1 ]; then wait_for web1 30; fi
  rm -rf "$WORK"
}
trap cleanup EXIT
trap 'exit 1' TERM HUP INT
remove_blocks # left by a check that was killed halfway

# Rules of the learner's own (from trying the TUTORIAL's iptables commands on web1's address) are
# not touched, but they change what the requests below see: say so. Only rules that hit go-hello's
# port: no port given, or 8080 (also in a --dports list); a rule for port 22 doesn't matter here.
OWN_RULES=""
if command -v iptables >/dev/null && [ -n "$WEB1_IPS" ]; then
  for ip in $WEB1_IPS; do
    OWN_RULES+=$(iptables -w 5 -S OUTPUT 2>/dev/null | grep -F -- "-d $ip/32" |
      grep -E -- '-j (DROP|REJECT)' | grep -vF -- "$TAG" |
      awk '!/--dport/ || /--dports? ([0-9]+,)*8080(,| |$)/' |
      sed 's/^-A /-D /')$'\n'
  done
  # Drop the empty lines: with no rule of the learner's own, OWN_RULES must be empty.
  OWN_RULES=$(grep -v '^$' <<<"$OWN_RULES")
fi
while IFS= read -r rule; do
  [ -z "$rule" ] || info "lb's firewall has a rule of your own that blocks web1; the check leaves it, so lb can't reach web1 (remove it: sudo iptables $rule)"
done <<<"$OWN_RULES"

# When nginx last read its configuration (its newest worker process started then): files changed
# after that, and devlab's address list (/etc/hosts) written after that, are not in use yet.
LOADED_AT=0
if [ -s /run/nginx.pid ]; then
  YOUNGEST=$(ps -o etimes= --ppid "$(cat /run/nginx.pid)" 2>/dev/null | sort -n | head -n 1 | tr -d ' ')
  [ -z "$YOUNGEST" ] || LOADED_AT=$(($(date +%s) - YOUNGEST))
fi

# --- the checks ----------------------------------------------------------------------------------
check "nginx runs and its configuration has no errors (nginx -t)" \
  'systemctl is-active --quiet nginx && nginx -t'
if [ "$LOADED_AT" -gt 0 ]; then
  NEWER=$(find /etc/nginx -type f -newermt "@$((LOADED_AT + 1))" 2>/dev/null | head -n 5 | tr '\n' ' ')
  [ -z "$NEWER" ] || info "changed after nginx last read its configuration, so not in use yet: $NEWER(sudo nginx -t && sudo systemctl reload nginx)"
fi

if [ -z "$LB_IP" ]; then
  for line in "20 requests to lb all get an answer from go-hello, from both web1 and web2" \
    "with web1 refusing connections, 10 of 10 requests to lb still get an answer" \
    "when web1 is reachable again, lb sends it requests again within 30 s" \
    "with web1 silent (it drops packets), 10 of 10 requests to lb get an answer, each in less than 3 s"; do
    check "$line (not checked: devlab could not find lb's address)" 'false'
  done
  finish
fi

# 1. Both servers get requests.
round 20 5
if [ "$N_OTHER" = 0 ] && { [ "$N_WEB1" = 0 ] || [ "$N_WEB2" = 0 ]; }; then
  # A server nginx marked as failed shortly before (a test of the learner's, a killed check) is
  # avoided for a few seconds: wait a little if it answers directly, then count again.
  MISSING=web1
  [ "$N_WEB1" = 0 ] || MISSING=web2
  if direct "$MISSING" && wait_for "$MISSING" 12; then round 20 5; fi
fi
SEEN_WEB2=$N_WEB2
SEEN_ANY=$((N_WEB1 + N_WEB2))
check "20 requests to lb all get an answer from go-hello, from both web1 and web2" \
  "[ $N_OTHER = 0 ] && [ $N_WEB1 -gt 0 ] && [ $N_WEB2 -gt 0 ]"
info "requests answered by web1: $N_WEB1, by web2: $N_WEB2, others: $N_OTHER (of $N_SENT)"
if [ "$N_OTHER" -gt 0 ] && [[ $OTHERS != *stock* ]]; then
  info "these requests failed:$OTHERS"
fi
for server in web1 web2; do
  count=N_WEB1
  [ "$server" = web1 ] || count=N_WEB2
  [ "${!count}" = 0 ] || continue
  [[ $OTHERS != *stock* ]] || continue
  if direct "$server"; then
    # With failed requests (502/504) nginx did try; the lines about them say why.
    [ "$N_OTHER" = 0 ] || continue
    info "$server answers lb directly on port 8080, but nginx sent it none of the requests (is it in the upstream? ip_hash or hash send one visitor always to the same server)"
  elif [ "$server" = web1 ] && [ -n "$OWN_RULES" ]; then
    info "web1 doesn't answer lb on port 8080: your own firewall rule above blocks it"
  else
    info "$server doesn't answer lb on port 8080 (is go-hello.service on $server running? sudo systemctl status go-hello there)"
  fi
done
if [ "$LOADED_AT" -gt 0 ] && [ "$(stat -c %Y /etc/hosts)" -gt $((LOADED_AT + 1)) ] \
  && [[ $OTHERS != *stock* ]] && { [ "$N_OTHER" -gt 0 ] || [ "$N_WEB1" = 0 ] || [ "$N_WEB2" = 0 ]; }; then
  info "devlab updated the addresses in /etc/hosts after nginx last read them (machines get new addresses after a restart): sudo systemctl reload nginx"
fi
if [[ $OTHERS == *stock* ]]; then
  info "lb's address shows nginx's stock page ('Welcome to nginx'): make your site the default one for port 80"
  # A site that answers only to the name lb (the stock site still the default) still gets the
  # failover tests, so this one mistake fails only the line above.
  ASK_HOST=lb
  round 6 5
  if [ "$N_WEB2" -gt 0 ]; then
    SEEN_WEB2=$N_WEB2
    SEEN_ANY=$((N_WEB1 + N_WEB2))
    info "with the name lb (Host: lb) your site answers; the tests below use that name"
  else
    ASK_HOST=""
  fi
fi

NOT_CHECKED=""
if ! command -v iptables >/dev/null; then
  NOT_CHECKED=" (not checked: iptables is missing on lb; click Reset)"
elif [ -z "$WEB1_IPS" ]; then
  NOT_CHECKED=" (not checked: lb can't find web1's address, getent hosts web1)"
elif [ -n "$OWN_RULES" ]; then
  NOT_CHECKED=" (not checked: your own firewall rule blocks web1, see above)"
elif [ "$SEEN_ANY" = 0 ]; then
  NOT_CHECKED=" (not checked: no request reached web1 or web2 through lb)"
elif [ "$SEEN_WEB2" = 0 ] && ! direct web2; then
  # web2 must work for the failover tests; it doesn't need to have had requests above (with
  # ip_hash or `backup` nginx still fails over to it).
  NOT_CHECKED=" (not checked: web2 doesn't answer lb on port 8080)"
fi

# 2. web1 refuses connections.
if [ -z "$NOT_CHECKED" ]; then
  BLOCKED=1
  add_block REJECT
  round 10 5
  remove_blocks
  check "with web1 refusing connections, 10 of 10 requests to lb still get an answer" \
    "[ $N_WEB2 = 10 ]"
  if [ "$N_WEB1" -gt 0 ]; then
    info "web1 still answered while lb blocked $WEB1_IPS: nginx uses another address for web1 (reload nginx after an address change)"
  fi
  if [ "$N_OTHER" -gt 0 ]; then
    info "$N_OTHER of $N_SENT requests failed ($OTHERS ): nginx gave up instead of trying web2 (proxy_next_upstream?)"
  fi

  # 3. web1 back in use.
  BACK=0
  wait_for web1 30 && BACK=1
  check "when web1 is reachable again, lb sends it requests again within 30 s" "[ $BACK = 1 ]"
  [ "$BACK" = 1 ] || info "nginx still avoids web1 30 s after it came back: a fail_timeout longer than ~25 s, or web1 isn't in the upstream"

  # 4. web1 goes silent.
  if [ "$BACK" = 1 ]; then
    add_block DROP
    round 10 4
    remove_blocks
    check "with web1 silent (it drops packets), 10 of 10 requests to lb get an answer, each in less than 3 s" \
      "[ $N_WEB2 = 10 ] && [ $SLOW = 0 ]"
    info "request times in seconds:$TIMES"
    if [ "$SLOW" -gt 0 ]; then
      info "a request waited 3 s or more: nginx waits for a silent server's connection for proxy_connect_timeout (60 s unless you set it) before it tries the next one; with keepalive connections to the upstream, a request sent on a connection that was already open waits proxy_read_timeout (also 60 s) instead"
    fi
    if [ "$N_OTHER" -gt 0 ]; then
      info "$N_OTHER of $N_SENT requests got no proper answer:$OTHERS"
    fi
  else
    check "with web1 silent (it drops packets), 10 of 10 requests to lb get an answer, each in less than 3 s (not checked: web1 wasn't back in use)" 'false'
  fi
else
  check "with web1 refusing connections, 10 of 10 requests to lb still get an answer$NOT_CHECKED" 'false'
  check "when web1 is reachable again, lb sends it requests again within 30 s$NOT_CHECKED" 'false'
  check "with web1 silent (it drops packets), 10 of 10 requests to lb get an answer, each in less than 3 s$NOT_CHECKED" 'false'
fi
finish
