#!/usr/bin/env bash
# Lab 2.10 solution on lb: an upstream with web1 and web2 as the default site for port 80, with a
# short connect timeout so a silent server costs a visitor about one second, once.
set -euo pipefail

cat >/etc/nginx/sites-available/hello-lb <<'SITE'
upstream hello_backends {
    server web1:8080 max_fails=1 fail_timeout=10s;
    server web2:8080 max_fails=1 fail_timeout=10s;
}

server {
    listen 80 default_server;
    listen [::]:80 default_server;
    server_name _;

    location / {
        proxy_pass http://hello_backends;
        proxy_connect_timeout 1s;
        proxy_next_upstream error timeout http_502 http_503 http_504;
        include proxy_params;
    }
}
SITE
rm -f /etc/nginx/sites-enabled/default
ln -sfn /etc/nginx/sites-available/hello-lb /etc/nginx/sites-enabled/hello-lb
nginx -t
# A restart, not a reload: on one vCPU the new workers of a reload need a moment to take over.
systemctl restart nginx
