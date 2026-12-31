#!/usr/bin/env bash
cat >/etc/rc.local <<'RC'
#!/bin/bash
APP_VERSION=green-tea PORT=8080 /opt/go-hello >>/var/log/app.log 2>&1 &
RC
chmod 755 /etc/rc.local
/etc/rc.local
