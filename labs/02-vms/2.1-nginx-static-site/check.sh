#!/usr/bin/env bash
# Lab 2.1 check. Commands are single-quoted on purpose (they run later, in check()).
# shellcheck disable=SC2016
# shellcheck source=/dev/null
source /opt/devlab/lib/check.sh

# The designer's files as setup left them (the learner may have edited ~/site-src since).
SRC=/var/lib/devlab/2.1-nginx-static-site/src
# web1's address on the lab network, the one other machines use (not 127.0.0.1).
WEB1_IP=$(ip -4 -o addr show scope global | awk '{print $4}' | cut -d/ -f1 | head -n 1)
export SRC WEB1_IP

check "nginx is enabled (starts at boot) and running" \
  'test "$(systemctl is-enabled nginx)" = enabled && systemctl is-active --quiet nginx'
check "the nginx configuration has no errors (nginx -t)" 'nginx -t'
check "http://localhost/ serves index.html from ~/site-src, unchanged" \
  'cmp -s <(curl -fs -m 5 http://localhost/) "$SRC/index.html"'
check "http://localhost/about.html serves about.html, unchanged" \
  'cmp -s <(curl -fs -m 5 http://localhost/about.html) "$SRC/about.html"'
check "a missing page (/missing) answers 404 with the site's own 404.html" '
  test "$(curl -s -m 5 -o /dev/null -w "%{http_code}" http://localhost/missing)" = 404 \
    && cmp -s <(curl -s -m 5 http://localhost/missing) "$SRC/404.html"'
# Under any name or address: a stock site that is still enabled answers to names the site doesn't
# claim. nginx must answer (curl succeeds), so "nothing runs" is not a pass.
check "the stock \"Welcome to nginx\" page is gone" '
  for host in localhost web1 "$WEB1_IP" any-name.invalid; do
    for path in / /index.nginx-debian.html; do
      body=$(curl -s -m 5 -H "Host: $host" "http://127.0.0.1$path") || exit 1
      if grep -qi "welcome to nginx" <<<"$body"; then exit 1; fi
    done
  done'
# A file the check drops into /var/www/acme comes back over HTTP only if nginx really serves that
# folder, whatever the config looks like; a link or a bind mount of ~/site-src there doesn't count.
# The trap removes the file again, so Check can run any time.
check "nginx serves the site from /var/www/acme (not from your home folder)" '
  test -d /var/www/acme && test ! -L /var/www/acme && ! mountpoint -q /var/www/acme || exit 1
  name=devlab-probe-$RANDOM$RANDOM.txt
  trap "rm -f /var/www/acme/$name" EXIT
  echo "$name" > "/var/www/acme/$name" && chmod 644 "/var/www/acme/$name" || exit 1
  test "$(curl -fs -m 5 "http://localhost/$name")" = "$name"'
check "nothing in /var/www/acme can be changed by every user (no world-writable files)" \
  'test -d /var/www/acme && test -z "$(find /var/www/acme ! -type l -perm -o+w -print -quit)"'
if [ -n "$WEB1_IP" ]; then
  check "the site also works on web1's own address (http://$WEB1_IP/), not only on localhost" \
    'cmp -s <(curl -fs -m 5 "http://$WEB1_IP/") "$SRC/index.html"'
else
  check "the site also works on web1's own address (devlab could not find web1's address)" 'false'
fi
finish
