#!/usr/bin/env bash
set -euo pipefail
# shellcheck source=/dev/null
source /opt/devlab/lib/apt.sh

devlab_apt_install nginx

install -d -m 755 /var/www/acme
install -m 644 /home/learner/site-src/* /var/www/acme/

cat > /etc/nginx/sites-available/acme <<'SITE'
server {
    listen 80 default_server;
    listen [::]:80 default_server;
    server_name _;

    root /var/www/acme;
    index index.html;
    error_page 404 /404.html;

    location / {
        try_files $uri $uri/ =404;
    }
}
SITE
rm -f /etc/nginx/sites-enabled/default
ln -sfn /etc/nginx/sites-available/acme /etc/nginx/sites-enabled/acme
nginx -t
systemctl enable nginx
systemctl restart nginx
