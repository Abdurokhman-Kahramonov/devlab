#!/usr/bin/env bash
# The user data of the servers: AWS runs this once, as root, when a new server starts.
# It writes the start of the app into /etc/rc.local, which runs at every start, and runs that.
cat >/etc/rc.local <<'RC'
#!/bin/bash
APP_VERSION=v1 PORT=8080 /opt/go-hello >>/var/log/app.log 2>&1 &
RC
chmod 755 /etc/rc.local
/etc/rc.local
