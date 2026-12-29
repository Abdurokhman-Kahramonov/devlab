#!/usr/bin/env bash
# Acme's price page: shows one file of S3 to everybody who comes to port 8080. (Timur)
# This is the user data of the launch template price-page: a new server runs it once, at its first start.

# What the page has to know.
cat >/etc/price-page.env <<'END'
FILE=acme-price-lists/prices/2026-12.csv
AWS_ACCESS_KEY_ID=@KEY_ID@
AWS_SECRET_ACCESS_KEY=@SECRET@
END

# The page itself. It runs once for each visitor: gets the file from S3 with the key, and shows it.
cat >/usr/local/bin/price-page <<'END'
#!/bin/bash
source /etc/price-page.env
while read -r line && [ "$line" != $'\r' ]; do :; done   # what the browser says; nobody needs it
printf 'HTTP/1.0 200 OK\r\nContent-Type: text/plain\r\n\r\n'
curl -s -m 10 --aws-sigv4 aws:amz:us-east-1:s3 --user "$AWS_ACCESS_KEY_ID:$AWS_SECRET_ACCESS_KEY" "$AWS_ENDPOINT_URL/$FILE"
END
chmod 755 /usr/local/bin/price-page

# Now, and at every later start of the server.
cat >/etc/rc.local <<'END'
#!/bin/bash
socat TCP-LISTEN:8080,fork,reuseaddr EXEC:/usr/local/bin/price-page >>/var/log/price-page.log 2>&1 &
END
chmod 755 /etc/rc.local
/etc/rc.local
