#!/usr/bin/env bash
# app-selfcheck: checks that the order app's data in /srv/app is complete and consistent, the way
# the app checks it when it starts. Exit code 0 = OK.
APP=/srv/app

if [ ! -f "$APP/VERSION" ] || [ ! -f "$APP/MANIFEST.sha256" ]; then
  echo "app-selfcheck: FAILED: no app data in $APP. Is the volume mounted? (findmnt $APP)"
  exit 1
fi

problems=0
version=$(cat "$APP/VERSION")
schema=$(sed -n 's/^schema=//p' "$APP/config/app.conf" 2>/dev/null)
echo "app-selfcheck: app version $version, data schema ${schema:-unknown}"
if [ "$version" != 1.4.2 ] || [ "$schema" != 3 ]; then
  echo "app-selfcheck:   this build of the app runs version 1.4.2 with data schema 3"
  problems=$((problems + 1))
fi

# Every file listed in the manifest must be there with the same SHA-256.
while read -r sum file; do
  if [ ! -f "$APP/$file" ]; then
    echo "app-selfcheck:   $file is missing"
    problems=$((problems + 1))
  elif [ "$(sha256sum <"$APP/$file" | cut -d' ' -f1)" != "$sum" ]; then
    echo "app-selfcheck:   $file has changed (checksum doesn't match the manifest)"
    problems=$((problems + 1))
  fi
done <"$APP/MANIFEST.sha256"

if [ "$problems" -eq 0 ]; then
  echo "app-selfcheck: OK"
  exit 0
fi
echo "app-selfcheck: FAILED ($problems problems)"
exit 1
