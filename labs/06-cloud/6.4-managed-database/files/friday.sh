#!/usr/bin/env bash
# Lab 6.4, the accident. ~/friday.sh starts this as root, because it writes down for the check what has happened. In the shop's
# database, three orders come in, and the table `vouchers` is dropped. Before that it makes sure that the learner can bring the table
# back: it is complete, and the snapshot is younger than it. If not, it stops with a reason, and nothing is changed.
#
# Orders and accident are one transaction. What will be written stands in the file friday-plan before, so that a second run after
# a kill can tell by the times of the orders whether the first one came through. friday-done is the end.
#
# When this script is killed, its psql may go on for some seconds, and the database may even finish without it. So the next run waits
# for both before it looks: for the programs of the first one, which have inherited the lock 8, and for its transaction, which holds
# a lock in the database (settled). Without that it would say "nothing was changed", and a moment later everything is.
set -uo pipefail
# shellcheck source=/dev/null
source /opt/devlab/lib/cloud.sh
cd / || exit 1
STATE=/var/lib/devlab/6.4-managed-database
# shellcheck source=/dev/null
source "$STATE/shop-db.sh"

stop() {
  echo "Friday can't begin: $1" >&2
  echo "Nothing was changed." >&2
  exit 1
}
over() {
  echo "Friday is over, and it doesn't come twice. The table vouchers was dropped, and three orders came in."
  exit 0
}
BROKEN="the cloud doesn't answer as it should. Try again in a moment. If it stays like this, click Reset."

[ "$(id -u)" = 0 ] || stop "start it with ~/friday.sh."
[ ! -e "$STATE/friday-done" ] || over
# A check works in the same database. It has this lock while it runs, and doesn't start while Friday has it.
exec 9>/run/devlab-check.lock
if ! flock -n 9; then
  echo "A check is running. Friday begins when it has finished..."
  flock -w 300 9 || stop "the check is still running."
  [ ! -e "$STATE/friday-done" ] || over
fi
exec 8>"$STATE/friday.lock"
if ! flock -n 8; then
  echo "An interrupted run of this script is still ending..."
  flock -w 70 8 || stop "an interrupted run of this script hasn't ended yet. Try again in a moment."
fi

DIR=$(devlab_cloud_temp folder) || stop "$BROKEN"
trap 'rm -rf "${DIR:?}"' EXIT
trap 'exit 1' INT TERM HUP

# --- Is everything there that will be needed afterwards? ---

devlab_cloud_services_ok || stop "$BROKEN"
devlab_cloud_root rds describe-db-instances --output json >"$DIR/databases" 2>/dev/null || stop "$BROKEN"
devlab_cloud_root rds describe-db-snapshots --output json >"$DIR/snapshots" 2>/dev/null || stop "$BROKEN"
read -r status address port < <(db_where "$DB" <"$DIR/databases")
[ -n "${status:-}" ] || stop "there is no database $DB yet."
[ "$status" = available ] || stop "the database $DB isn't ready. Its status is \"$status\"."
password=$(db_password) || stop "there is no DB_PASSWORD in ~/shop/db.env."
q() { db_sql "$address" "$port" "$password" "$1" 2>"$DIR/error"; }
# settled: no transaction of Friday is still running in the database. It holds the lock 64 until its end.
settled() { q 'select pg_advisory_xact_lock(64)'; }
if [ -e "$STATE/friday-plan" ]; then devlab_cloud_until 25 settled; fi
if ! facts=$(q "$DB_FACTS"); then
  if grep -q 'password authentication failed' "$DIR/error"; then
    stop "the database $DB refuses the password from ~/shop/db.env."
  elif grep -q 'database "shop" does not exist' "$DIR/error"; then
    stop "in the database server $DB, there is no database with the name shop."
  fi
  stop "$BROKEN"
fi
IFS='|' read -r products orders _ _ comment <<<"$facts"

# came_through: yes when the orders of the plan are in the database, no when none of them is; nothing when nobody knows.
came_through() {
  local number
  [ -s "$STATE/friday-plan" ] || { echo no; return; }
  devlab_cloud_until 25 settled || return 0
  number=$(q "select count(*) from public.orders where created_at in ($(times))") || return 0
  case "$number" in 3) echo yes ;; 0) echo no ;; esac
}
# times: the times of the planned orders, as a list for SQL.
times() { awk '{ printf "%s'\''%s'\''::timestamptz", (NR > 1 ? ", " : ""), $3 }' "$STATE/friday-plan"; }
# In microseconds since 1970.
moment() { date -u -d "$1" +%s%6N 2>/dev/null; }

case "$products$orders" in tt) ;; *) stop "the shop's tables aren't in the database $DB. Start the shop with this database first." ;; esac
THROUGH=$(came_through)
[ -n "$THROUGH" ] || stop "$BROKEN"

if [ "$THROUGH" = no ]; then
  case "$(vouchers_at vouchers "$address" "$port" "$password")" in
    good) ;;
    none) stop "the table vouchers isn't in the database. Load ~/shop/vouchers.sql, and then take the snapshot." ;;
    locked) stop "another psql is still open, in the middle of a transaction, and holds the table vouchers. Close it." ;;
    short | changed | nokey) stop "the table vouchers in the database isn't as in ~/shop/vouchers.sql. Drop it, load the file again, and take a new snapshot." ;;
    *) stop "$BROKEN" ;;
  esac
  read -r owner state taken < <(jq -r --arg name "$SNAPSHOT" '.DBSnapshots[]? | select(.DBSnapshotIdentifier == $name)
    | "\(.DBInstanceIdentifier) \(.Status) \(.SnapshotCreateTime)"' "$DIR/snapshots")
  [ -n "${owner:-}" ] || stop "there is no snapshot with the name $SNAPSHOT. After Friday, you would need it."
  [ "$owner" = "$DB" ] || stop "the snapshot $SNAPSHOT is of another database ($(tr -cd 'a-z0-9-' <<<"$owner")). Take one of $DB."
  [ "$state" = available ] || stop "the snapshot $SNAPSHOT isn't ready yet. Try again in a moment."
  [[ $comment =~ ^loaded\ [0-9]{4}-[0-9]{2}-[0-9]{2}T[0-9:]{8}\.[0-9]{6}Z$ ]] ||
    stop "the table vouchers doesn't say when it was loaded. Drop it, load ~/shop/vouchers.sql again, and take a new snapshot."
  taken=$(moment "$taken")
  loaded=$(moment "${comment#loaded }")
  [[ $taken =~ ^[0-9]{16}$ && $loaded =~ ^[0-9]{16}$ ]] || stop "$BROKEN"
  [ "$taken" -gt "$loaded" ] ||
    stop "the snapshot $SNAPSHOT is older than the table vouchers, so the vouchers aren't in it. Delete it and take a new one."

  # --- The plan ---
  # That of an interrupted run is used again, if its products are still there: should that run come through after all, its orders are
  # the ones that are noted below.
  if [ ! -s "$STATE/friday-plan" ] ||
    [ "$(q "select count(*) from public.products where id in ($(cut -d' ' -f1 "$STATE/friday-plan" | paste -sd,))")" != 3 ]; then
    ids=$(q "select id from public.products where name !~ '^devlab-check-' order by id limit 3") || stop "$BROKEN"
    [[ $ids =~ ^[0-9]+$'\n'[0-9]+$'\n'[0-9]+$ ]] || stop "the shop needs three products at least in its table products."
    now=$(date -u +%Y-%m-%dT%H:%M:%S)
    part=$((RANDOM * 30))
    : >"$STATE/friday-plan.new" || stop "$BROKEN"
    while read -r id; do
      part=$((part + 1000 + RANDOM % 4000))
      printf '%s %s %s.%06dZ\n' "$id" "$((RANDOM % 5 + 1))" "$now" "$part" >>"$STATE/friday-plan.new" || stop "$BROKEN"
    done <<<"$ids"
    mv "$STATE/friday-plan.new" "$STATE/friday-plan" || stop "$BROKEN"
  fi

  # --- Friday ---
  sql="begin; select pg_advisory_xact_lock(64);"
  while read -r id quantity at; do
    sql+=" insert into public.orders (product_id, quantity, total_cents, created_at) values
      ($id, $quantity, (select price_cents * $quantity from public.products where id = $id), '$at');"
  done <"$STATE/friday-plan"
  if ! q "$sql drop table public.vouchers; commit;" >/dev/null; then
    # Before came_through asks, which writes the same file.
    refused=$(grep -cE 'lock timeout|depend' "$DIR/error")
    THROUGH=$(came_through)
    if [ "$THROUGH" = no ] && [ "$refused" = 0 ]; then
      stop "$BROKEN"
    elif [ "$THROUGH" = no ]; then
      stop "the database doesn't let anybody drop the table vouchers. Is another psql still open, in the middle of a transaction? Or does a view need the table?"
    elif [ "$THROUGH" != yes ]; then
      echo "Something went wrong in the middle of Friday, and nobody knows how far it came. Run ~/friday.sh again." >&2
      exit 1
    fi
  fi
fi

# --- For the check: the orders with their numbers. And the file with the vouchers goes, too. ---
if ! q "$(db_orders "created_at in ($(times))")" >"$DIR/orders" || [ "$(wc -l <"$DIR/orders")" != 3 ]; then
  echo "Friday has happened, but the database doesn't answer any more. Run ~/friday.sh again." >&2
  exit 1
fi
devlab_cloud_learner rm -f /home/learner/shop/vouchers.sql >/dev/null
cp "$DIR/orders" "$STATE/friday-orders" && touch "$STATE/friday-done" || exit 1

cat <<TEXT
Friday, 09:00   The big sale begins.
Friday, 11:02   Three orders are in already:
$(awk -F'|' '{ printf "                order %s: product %s, %s pieces\n", $1, $2, $3 }' "$DIR/orders")
Friday, 11:20   Timur wants to clean up the vouchers of last year. In his window it says
                    shop=> DROP TABLE vouchers;
                He thought it was the window with the test database.
Friday, 11:21   "Your shop says that my voucher doesn't exist!" The first customer calls.
Friday, 11:25   And the file ~/shop/vouchers.sql? Somebody has tidied up: "It is in the database now, isn't it?"

The table vouchers is gone, and so is the file. The three orders must stay: these customers have paid.
TEXT
