#!/usr/bin/env bash
# upgrade-app: upgrades the data of the order app in /srv/app from version 1.4.2 to 2.0.0.
# (Lab 2.6: this "migration" has a bug and leaves the data half converted.)
set -uo pipefail

APP=/srv/app
# For devlab's check (lab 2.6): the device mounted on /srv/app and the logical volumes that existed
# when an upgrade started.
LOG_DIR=/var/lib/devlab/2.6-snapshot-rollback
LOG=$LOG_DIR/upgrade.log

if [ "$(id -u)" -ne 0 ]; then
  echo "upgrade-app: the data belongs to root; run: sudo upgrade-app" >&2
  exit 1
fi
if [ ! -f "$APP/VERSION" ]; then
  echo "upgrade-app: no app data in $APP. Is the volume mounted? (findmnt $APP)" >&2
  exit 1
fi
version=$(cat "$APP/VERSION")
if [ "$version" != 1.4.2 ]; then
  echo "upgrade-app: the data is at version $version, this upgrade needs 1.4.2. Nothing done." >&2
  exit 1
fi

install -d -m 700 "$LOG_DIR"
[ -e "$LOG" ] || install -m 600 /dev/null "$LOG"
# RUN|time|source|mounted|app: the device mounted on /srv/app by name and by device numbers
# (major:minor), and the device numbers of /dev/vgdata/app at this moment (empty when not there).
mounted_dev=
mountpoint -q "$APP" && mounted_dev=$(mountpoint -d "$APP")
app_dev=$(stat -L -c '%Hr:%Lr' /dev/vgdata/app 2>/dev/null)
{
  echo "RUN|$(date -u +%FT%TZ)|$(findmnt -n -o SOURCE -M "$APP" | tail -n 1)|$mounted_dev|$app_dev"
  lvs --noheadings --separator '|' -o lv_name,lv_attr,origin vgdata 2>&1 | sed 's/^ *//; s/^/LV|/'
} >>"$LOG"

echo "Upgrading the order app data: 1.4.2 -> 2.0.0"
echo "[1/3] Converting orders to the 2.0 format..."
awk -F, 'BEGIN { OFS = "," }
  NR == 1 { print "id,customer,amount,currency,created_at"; next }
  { print $1, $2, $4 * 100, "EUR", $6 }' "$APP/data/orders.csv" >"$APP/data/orders.csv.new"
mv "$APP/data/orders.csv.new" "$APP/data/orders.csv"
sleep 1

echo "[2/3] Merging customers into accounts..."
awk -F, 'NR > 1 { print "acct-" $1 "," $3 }' "$APP/data/customers.csv" >"$APP/data/accounts.csv"
rm "$APP/data/customers.csv"
echo 2.0.0 >"$APP/VERSION"
sed -i 's/^schema=.*/schema=4/' "$APP/config/app.conf"
sleep 1

echo "[3/3] Converting product prices..."
head -n 17 "$APP/data/products.csv" >"$APP/data/products.csv.new"
mv "$APP/data/products.csv.new" "$APP/data/products.csv"
echo "ERROR: products.csv line 18: price 'N/A' is not a number" >&2
echo >&2
echo "upgrade-app: the migration FAILED at step 3 of 3." >&2
echo "The data in $APP is now half converted: the app can't use it. Restore what you had before." >&2
exit 1
