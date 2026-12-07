#!/usr/bin/env bash
set -euo pipefail

# go-hello: loopback only, its own throwaway user (DynamicUser), restarted after a crash. HOST is
# set explicitly: without it go-hello listens on every address.
cat >/etc/systemd/system/go-hello.service <<'UNIT'
[Unit]
Description=go-hello demo app
After=network.target

[Service]
Environment=HOST=127.0.0.1
Environment=PORT=9001
ExecStart=/opt/go-hello/go-hello
DynamicUser=yes
Restart=on-failure
RestartSec=1

[Install]
WantedBy=multi-user.target
UNIT

# py-hello: the Flask app served by gunicorn.
cat >/etc/systemd/system/py-hello.service <<'UNIT'
[Unit]
Description=py-hello demo app (gunicorn)
After=network.target

[Service]
ExecStart=/usr/bin/gunicorn --chdir /opt/py-hello --bind 127.0.0.1:9002 app:app
DynamicUser=yes
Restart=on-failure
RestartSec=1

[Install]
WantedBy=multi-user.target
UNIT

systemctl daemon-reload
systemctl enable --now go-hello.service py-hello.service

for app in go py; do
  port=9001
  [ "$app" = py ] && port=9002
  cat >"/etc/nginx/sites-available/$app.lab.internal" <<SITE
server {
    listen 80;
    listen [::]:80;
    server_name $app.lab.internal;

    location / {
        proxy_pass http://127.0.0.1:$port;
        include proxy_params;
    }
}
SITE
  ln -sfn "/etc/nginx/sites-available/$app.lab.internal" "/etc/nginx/sites-enabled/$app.lab.internal"
done
nginx -t
systemctl restart nginx

for port in 9001 9002; do
  for _ in $(seq 30); do
    curl -fs -m 2 "http://127.0.0.1:$port/health" >/dev/null && break
    sleep 1
  done
done
