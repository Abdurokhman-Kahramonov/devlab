#!/usr/bin/env bash
set -euo pipefail
# shellcheck source=/dev/null
source /opt/devlab/lib/shop.sh

# The shop on 127.0.0.1 only, through a drop-in (what `systemctl edit shop` writes).
install -d -m 755 /etc/systemd/system/shop.service.d
printf '[Service]\nEnvironment=SERVER_ADDRESS=127.0.0.1\n' \
  > /etc/systemd/system/shop.service.d/override.conf
systemctl daemon-reload
systemctl restart shop

install -d -m 755 /var/www/maintenance
install -m 644 /home/learner/maintenance.html /var/www/maintenance/maintenance.html

cat > /etc/nginx/sites-available/shop <<'SITE'
server {
    listen 80 default_server;
    listen [::]:80 default_server;
    server_name _;

    location / {
        proxy_pass http://127.0.0.1:8080;
        proxy_set_header Host $host;
        proxy_set_header X-Real-IP $remote_addr;
        proxy_set_header X-Forwarded-For $proxy_add_x_forwarded_for;
        proxy_set_header X-Forwarded-Proto $scheme;
    }

    error_page 502 503 504 /maintenance.html;
    location = /maintenance.html {
        root /var/www/maintenance;
        internal;
    }
}
SITE
rm -f /etc/nginx/sites-enabled/default
ln -sfn /etc/nginx/sites-available/shop /etc/nginx/sites-enabled/shop
nginx -t
systemctl restart nginx
devlab_wait_shop 120
