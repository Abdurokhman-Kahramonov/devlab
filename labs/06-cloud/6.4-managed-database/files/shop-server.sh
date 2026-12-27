#!/usr/bin/env bash
# Acme's shop. This is the user data of the launch template shop: a new server runs it once, at its first start.
# No password is in here. The settings are in S3, and the server reads them with its role.

# The shop itself: gets its settings, and starts. When it ends, it starts again after 10 seconds.
cat >/usr/local/bin/shop <<'END'
#!/bin/bash
umask 077
while :; do
  # Without its settings the shop must not start: it would keep the orders in its memory, and nobody would notice.
  if s3get acme-shop-settings/shop.env >/etc/shop.env; then
    (
      while IFS='=' read -r name value || [ -n "$name" ]; do
        # Without the end of a line from Windows, and without quotes around the value.
        value=${value%$'\r'} && value=${value#\"} && value=${value%\"}
        case "$name" in DB_URL | DB_USER | DB_PASSWORD | LOG_FORMAT) export "$name=$value" ;; esac
      done </etc/shop.env
      exec java -Xmx256m -jar /opt/shop.jar
    )
  fi
  echo "The shop has ended, or got no settings. It tries again in 10 seconds."
  sleep 10
done
END
chmod 755 /usr/local/bin/shop

# Now, and at every later start of the server.
cat >/etc/rc.local <<'END'
#!/bin/bash
/usr/local/bin/shop >>/var/log/shop.log 2>&1 &
END
chmod 755 /etc/rc.local
/etc/rc.local
