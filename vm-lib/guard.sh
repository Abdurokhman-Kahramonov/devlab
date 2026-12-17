#!/usr/bin/env bash
# devlab helper for web pages of servers inside a VM that have no login, or one that everybody knows
# (D51, D57), installed at /opt/devlab/lib/guard.sh. Gitea and Jenkins (VM `ci`), Grafana, Prometheus
# and Alertmanager (VM `mon`), Juice Shop (VM `sec`, D59) use devlab_guard; GitLab only the rule, in
# its own nginx. Needs the package nginx; nginx's own service may run too, or be masked as on `ci`,
# where port 80 is taken.

# What the web servers here answer to (D51), as nginx sees it in "<client> <own address> <host>": an
# IP address, or the VM's name, and that only from inside the VM: on a strange network, somebody else
# may answer for a short name like `ci`.
DEVLAB_GUARD_ADDRESS='^[^ ]+ [^ ]+ ([0-9]{1,3}([.][0-9]{1,3}){3}|[[][0-9a-f:.]+[]])$'
DEVLAB_GUARD_INSIDE='^([^ ]+) \1 (ci|gitlab|mon|sec|localhost)$'

# A rule for devlab_guard (Juice Shop, D59): a page of another website, open in the same browser,
# can't read from the server, write to it or open a WebSocket. A browser sends Origin with POST forms,
# with every cross-origin request that can read the answer, and with WebSockets; that Origin must be
# the address in the browser's bar (Host, with its port). Sec-Fetch-Site (sent only over HTTPS and to
# localhost, so not to http://<VM>:3000 today) refuses cross-site requests too, except navigation:
# a link from devlab's lesson page (target=_blank) must still open Juice Shop. A request without these
# headers (curl, the checks) passes, and so do the server's own pages. Other websites' plain GETs
# (images, links, no-cors) still reach it: accepted in D59.
# shellcheck disable=SC2016,SC2034 # nginx variables; used by sec.sh
DEVLAB_GUARD_SAME_ORIGIN='    # Only for its own pages, not for other websites in the same browser (D59).
    set $devlab_fetch "$http_sec_fetch_site $http_sec_fetch_mode";
    if ($devlab_fetch ~ "^cross-site (?!navigate$)") {
      return 403 "This page does not answer other websites.\n";
    }
    set $devlab_origin $http_origin;
    if ($http_origin = "") {
      set $devlab_origin "http://$http_host";
    }
    if ($devlab_origin != "http://$http_host") {
      return 403 "This page does not answer other websites.\n";
    }'

# devlab_guard <service> <port> <port behind> [IPv4 address behind] [rule]: nginx on <port> in front
# of the web pages of <service>, which listens on <IPv4 address behind>:<port behind> (default 127.0.0.1;
# Juice Shop's container has its own address on a Docker network that can't publish ports). A website
# that points its own name at the VM (DNS rebinding), to use the login that everybody knows, gets 403.
# <rule>: more nginx lines for this service's server block, checked right after the name (Juice Shop:
# no requests from other websites, DEVLAB_GUARD_SAME_ORIGIN); without one the file is the same as
# before rules existed. It starts and stops with the service.
devlab_guard() {
  local service=$1 port=$2 behind=$3 address=${4:-127.0.0.1} rule=${5:+$5$'\n'} run=/run/devlab-guard-$1
  [ -x /usr/sbin/nginx ] || return 1
  install -d -m 755 /etc/devlab-guard || return 1
  cat >"/etc/devlab-guard/$service.conf" <<NGINX || return 1
worker_processes 1;
pid $run/nginx.pid;
events {}
http {
  access_log off;
  server_tokens off;
  default_type text/plain;
  client_body_temp_path $run/body;
  proxy_temp_path $run/proxy;
  fastcgi_temp_path $run/fastcgi;
  uwsgi_temp_path $run/uwsgi;
  scgi_temp_path $run/scgi;
  map \$http_upgrade \$connection_upgrade {
    default upgrade;
    "" "";
  }
  server {
    listen $port;
    listen [::]:$port;
    set \$who "\$remote_addr \$server_addr \$host";
    if (\$who !~ "$DEVLAB_GUARD_INSIDE|$DEVLAB_GUARD_ADDRESS") {
      return 403 "This page only answers at the address of the VM: http://\$server_addr:$port/\n";
    }
${rule}    # Not inside a frame of another website, which could trick people into clicking.
    add_header X-Frame-Options SAMEORIGIN always;
    # Image layers, git pushes and Jenkins's command line: any size, passed on as it comes.
    client_max_body_size 0;
    location / {
      proxy_pass http://$address:$behind;
      proxy_http_version 1.1;
      proxy_request_buffering off;
      proxy_buffering off;
      proxy_read_timeout 1h;
      proxy_send_timeout 1h;
      proxy_set_header Host \$http_host;
      proxy_set_header X-Real-IP \$remote_addr;
      proxy_set_header X-Forwarded-For \$remote_addr;
      proxy_set_header X-Forwarded-Proto http;
      proxy_set_header Upgrade \$http_upgrade;
      proxy_set_header Connection \$connection_upgrade;
    }
  }
}
NGINX
  cat >/etc/systemd/system/devlab-guard@.service <<'UNIT' || return 1
[Unit]
Description=devlab: refuses foreign host names in front of %i
After=%i.service
PartOf=%i.service
StartLimitIntervalSec=0

[Service]
User=www-data
RuntimeDirectory=devlab-guard-%i
ExecStart=/usr/sbin/nginx -e stderr -c /etc/devlab-guard/%i.conf -g 'daemon off;'
Restart=always
RestartSec=1

[Install]
WantedBy=%i.service
UNIT
  systemctl daemon-reload && systemctl enable "devlab-guard@$service" >/dev/null 2>&1
}

# devlab_guard_test <url>: whether a foreign host name is refused. Every script here uses the right
# name, so nothing else would show that the guard is gone. <url> must be a page that the server itself
# shows to everybody.
devlab_guard_test() {
  local code
  code=$(curl -s -m 30 -o /dev/null -w '%{http_code}' -H 'Host: devlab.invalid' "$1")
  if [ "$code" != 403 ]; then
    echo "Note: ${1%/*} is not protected from other websites (answer $code instead of 403)." >&2
    return 1
  fi
}
