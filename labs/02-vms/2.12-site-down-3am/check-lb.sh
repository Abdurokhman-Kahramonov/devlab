#!/usr/bin/env bash
# Lab 2.12 check on lb. It only reads: nginx's state and `nginx -t`, and the products the way a
# visitor gets them (lb's own address, port 80), compared with the answer setup saved while
# everything worked. Check can be clicked again.
# shellcheck source=/dev/null
source /opt/devlab/lib/check.sh

LAB=2.12-site-down-3am
STATE=/var/lib/devlab/$LAB
LB_IP=$(ip -4 -o addr show scope global | awk '{print $4}' | cut -d/ -f1 | head -n 1)
WORK=$(mktemp -d)
trap 'rm -rf "$WORK"' EXIT

ACTIVE=0
systemctl is-active --quiet nginx && ACTIVE=1
SYNTAX=0
nginx -t >/dev/null 2>&1 && SYNTAX=1
check "nginx on lb runs and its configuration has no errors (nginx -t)" "[ $ACTIVE = 1 ] && [ $SYNTAX = 1 ]"
[ "$SYNTAX" = 1 ] || info "sudo nginx -t on lb reports an error"
if [ "$SYNTAX" = 1 ] && [ "$ACTIVE" = 0 ]; then
  info "nginx is not running on lb (systemctl status nginx)"
fi

# --- the shop through lb -------------------------------------------------------------------------
: >"$WORK/body"
CODE=$(curl -s -m 10 -o "$WORK/body" -w '%{http_code}' "http://${LB_IP:-127.0.0.1}/api/products" 2>/dev/null)
CURL_RC=$?
WAS=$(cat "$STATE/products.sha256" 2>/dev/null)
NOW=$(sha256sum <"$WORK/body" | cut -d' ' -f1)
check "http://lb/api/products answers with all the shop's products, the same list as before the outage" \
  "[ '$CODE' = 200 ] && [ -n '$WAS' ] && [ '$NOW' = '$WAS' ]"
if [ -z "$WAS" ]; then
  info "devlab's note of the products from before the outage is missing: click Reset"
elif [ "$CURL_RC" = 28 ]; then
  info "lb took more than 10 s to answer (nginx waits for the app behind it)"
elif [ "$CODE" = 000 ]; then
  info "nothing answers on lb's port 80"
elif [ "$CODE" != 200 ]; then
  info "lb answers HTTP $CODE"
elif [ "$NOW" != "$WAS" ]; then
  COUNT=$(jq length "$WORK/body" 2>/dev/null)
  info "lb answers, but not with the products from before the outage (${COUNT:-no} products in the answer)"
fi
# nginx looks up web1's address when it (re)loads (its youngest worker started then). After a
# computer restart devlab writes the machines' new addresses into /etc/hosts, which can be later
# than nginx's start at boot: requests then go to web1's old address (502 or a long wait).
if [ "$CODE" != 200 ] && [ "$ACTIVE" = 1 ] && [ -s /run/nginx.pid ]; then
  YOUNGEST=$(ps -o etimes= --ppid "$(cat /run/nginx.pid)" 2>/dev/null | sort -n | head -n 1 | tr -d ' ')
  if [ -n "$YOUNGEST" ] && [ "$(stat -c %Y /etc/hosts)" -gt $(($(date +%s) - YOUNGEST + 1)) ]; then
    info "devlab updated the addresses in /etc/hosts after nginx last read them (machines get new addresses after a restart): sudo systemctl reload nginx"
  fi
fi

# --- the note ------------------------------------------------------------------------------------
NOTE=/home/learner/postmortem.md
if [ -s "$NOTE" ]; then
  info "postmortem found: $NOTE, $(wc -l <"$NOTE") line(s). Not checked; it's for the team."
else
  info "no postmortem yet: write ~/postmortem.md on lb (what broke, how you found it, how you fixed it). Not checked, but it is how a team learns from a night like this."
fi
finish
