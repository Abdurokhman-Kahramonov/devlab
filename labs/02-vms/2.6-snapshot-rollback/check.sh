#!/usr/bin/env bash
# Lab 2.6 check. Commands are single-quoted on purpose (they run later, in check()).
# The check only reads: the upgrade log, LVM's view of vgdata, the mount, the files. It changes
# nothing, so Check can be clicked again.
# shellcheck disable=SC2016
# shellcheck source=/dev/null
source /opt/devlab/lib/check.sh

LAB=2.6-snapshot-rollback
ANSWERS=/var/lib/devlab/$LAB
LOG=$ANSWERS/upgrade.log
MNT=/srv/app
export ANSWERS LOG MNT

# --- upgrade-app ran while a snapshot of vgdata/app existed --------------------------------------
# upgrade-app writes "RUN|time|source|mounted|app" (the device mounted on /srv/app by name and by
# device numbers, and the device numbers of /dev/vgdata/app at that moment) and then one
# "LV|name|attr|origin" line per logical volume (from lvs) before it touches the data. A run counts
# when it upgraded vgdata/app itself (the mounted device numbers are app's, whatever name was used
# to mount it; not the snapshot mounted in its place) and its own lvs lines show a snapshot (attr
# starting with s, S while merging) whose origin is app. A log from an older upgrade-app has only
# "RUN|time|source": then the source name must be vgdata/app's.
# ON_APP is awk source text, always expanded quoted; exported for check's bash -c.
# shellcheck disable=SC2089
ON_APP='function on_app_run() { return NF >= 5 ? ($4 != "" && $4 == $5) : ($3 == "/dev/mapper/vgdata-app") }'
# shellcheck disable=SC2090
export ON_APP
upgrade_with_snapshot() {
  awk -F'|' "$ON_APP"'
    function flush() { if (on_app && snap) found = 1 }
    $1 == "RUN" { flush(); on_app = on_app_run(); snap = 0; next }
    $1 == "LV" && $3 ~ /^[sS]/ && $4 == "app" { snap = 1 }
    END { flush(); exit !found }' "$LOG"
}
export -f upgrade_with_snapshot
check "upgrade-app ran while a snapshot of vgdata/app existed (its log shows lvs at that moment)" \
  'test -f "$LOG" && upgrade_with_snapshot'
if [ ! -f "$LOG" ]; then
  info "upgrade-app hasn't run yet (sudo upgrade-app)"
elif ! upgrade_with_snapshot; then
  last=$(awk -F'|' '$1 == "RUN" {t = $2} END {print t}' "$LOG")
  last_src=$(awk -F'|' '$1 == "RUN" {s = $3} END {print s}' "$LOG")
  last_on_app=$(awk -F'|' "$ON_APP"' $1 == "RUN" {a = on_app_run()} END {print a + 0}' "$LOG")
  lvs_then=$(awk -F'|' '$1 == "RUN" {l = ""} $1 == "LV" {l = l " " $2} END {print l}' "$LOG")
  if [ "$last_on_app" != 1 ]; then
    info "upgrade-app last ran at $last on ${last_src:-an unknown device} mounted at /srv/app, not on vgdata/app: the upgrade has to run on the app's own volume, with the snapshot taken of it first"
  else
    info "upgrade-app last ran at $last; vgdata then had only:${lvs_then:- nothing}. Take the snapshot first, then run the upgrade"
  fi
fi

# --- /srv/app is vgdata/app again ---------------------------------------------------------------
# The file system mounted at /srv/app is the one on /dev/vgdata/app (same device numbers).
mounted_from_app() {
  mountpoint -q "$MNT" && test -b /dev/vgdata/app \
    && test "$(mountpoint -d "$MNT")" = "$(stat -L -c '%Hr:%Lr' /dev/vgdata/app)"
}
export -f mounted_from_app
check "/srv/app is mounted from vgdata/app" 'mounted_from_app'
MOUNTED=0
if mounted_from_app; then
  MOUNTED=1
elif mountpoint -q "$MNT"; then
  info "/srv/app is mounted from $(findmnt -n -o SOURCE -M "$MNT" | tail -n 1), not from /dev/vgdata/app"
else
  info "nothing is mounted on /srv/app; after a merge, mount it again (sudo mount /srv/app reads /etc/fstab)"
fi
export MOUNTED
NOT_SEEN=""
[ "$MOUNTED" = 1 ] || NOT_SEEN=" (not checked: /srv/app isn't mounted from vgdata/app)"

# --- the data -----------------------------------------------------------------------------------
# Every original file with its original content, and nothing the upgrade added.
check "every file in /srv/app has its content from before the upgrade, and nothing the upgrade added is left$NOT_SEEN" \
  'test "$MOUNTED" = 1 && cd "$MNT" && sha256sum --quiet -c "$ANSWERS/files.sha256" \
    && test ! -e data/accounts.csv && test ! -e data/orders.csv.new && test ! -e data/products.csv.new'
check "app-selfcheck passes$NOT_SEEN" 'test "$MOUNTED" = 1 && /usr/local/bin/app-selfcheck'

# --- the snapshot was merged --------------------------------------------------------------------
# No snapshot of app is left, and app isn't waiting for a merge (attr "O": an origin with a merging
# snapshot). A running merge (device-mapper target "snapshot-merge") is finished by LVM's poller,
# which looks every 15 s (after a merge at boot, for example): wait up to 20 s for it then. A merge
# that waits for the next activation won't finish by itself, so no waiting for that one.
snapshots_of_app() { lvs --noheadings -o lv_name -S 'origin=app' vgdata 2>/dev/null | tr -d ' '; }
app_attr() { lvs --noheadings -o lv_attr vgdata/app 2>/dev/null | tr -d ' '; }
merged() { test -n "$(app_attr)" && test -z "$(snapshots_of_app)" && [[ "$(app_attr)" != O* ]]; }
merge_running() { dmsetup table vgdata-app 2>/dev/null | grep -q snapshot-merge; }
export -f snapshots_of_app app_attr merged
MERGE_WAIT=1
merge_running && MERGE_WAIT=20
retry "the snapshot was merged: vgdata has no snapshot of app left, and no merge is waiting" "$MERGE_WAIT" 'merged'
if ! merged; then
  if merge_running; then
    info "LVM is still finishing the merge; click Check again in a few seconds"
  elif [[ "$(app_attr)" == O* ]]; then
    info "a merge is waiting: lvconvert --merge was run while vgdata/app was in use (mounted), so LVM starts it the next time the volume is activated; unmount /srv/app, then deactivate and activate vgdata/app (lvchange -an / -ay)"
  elif [ -n "$(snapshots_of_app)" ]; then
    info "vgdata still has a snapshot of app: $(snapshots_of_app | paste -sd ' ')"
    if lvs --noheadings -o lv_attr -S 'origin=app' vgdata 2>/dev/null | tr -d ' ' | grep -q '^....I'; then
      info "that snapshot is invalid: it filled up (it was too small for the changes), so it can't be merged"
    fi
  fi
fi

# A merge brings back the very same files (same inode numbers and change times as before the
# upgrade); files copied back from a backup are new files, with new change times.
same_files() {
  local ino ctime path
  cd "$MNT" || return 1
  while read -r ino ctime path; do
    test "$(find "$path" -maxdepth 0 -printf '%i %C@' 2>/dev/null)" = "$ino $ctime" || return 1
  done <"$ANSWERS/files.stat"
}
export -f same_files
check "the files in /srv/app are the originals the merge brought back, not copies made later$NOT_SEEN" \
  'test "$MOUNTED" = 1 && same_files'
if [ "$MOUNTED" = 1 ] && ! (same_files) && (cd "$MNT" && sha256sum --quiet -c "$ANSWERS/files.sha256") >/dev/null 2>&1; then
  info "the content is right, but the files were written after the upgrade (copied back?). Roll back with the snapshot: lvconvert --merge"
fi
finish
