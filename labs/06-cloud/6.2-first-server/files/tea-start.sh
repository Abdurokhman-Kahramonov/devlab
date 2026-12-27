#!/usr/bin/env bash
echo "This is the user data. I run as $(id -un)."

cat >/etc/rc.local <<'END'
#!/bin/bash
PORT=8080 APP_VERSION=green-tea /opt/go-hello >>/var/log/app.log 2>&1 &
END
chmod 755 /etc/rc.local

/etc/rc.local
