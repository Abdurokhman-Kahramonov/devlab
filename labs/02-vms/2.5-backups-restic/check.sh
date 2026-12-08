#!/usr/bin/env bash
# Lab 2.5 check. Commands are single-quoted on purpose (they run later, in check()).
#
# The check runs the learner's backup.sh twice like a cron job, with the smallest environment a cron
# gives (env -i, PATH=/usr/bin:/bin, no stdin; Ubuntu's cron adds /etc/environment's PATH and LANG),
# each time in a private mount namespace (unshare), so nothing it does lands in the real repository:
#  1. against a copy of /backup/restic bind-mounted over it, with a fresh marker file in
#     /srv/appdata and a wrapper bind-mounted over the restic binary that records every restic
#     command the script runs (the forget policy is read from what really ran, not from the text);
#  2. with an empty read-only folder over /backup/restic, where the backup must fail and the script
#     must say so with its exit code.
# The marker file and the copy are removed by the EXIT trap, so Check can be clicked again and the
# repository never grows because of the check.
# shellcheck disable=SC2016
# shellcheck source=/dev/null
source /opt/devlab/lib/check.sh

LAB=2.5-backups-restic
ANSWERS=/var/lib/devlab/$LAB
REPO=/backup/restic
PWFILE=/root/.restic-password
SCRIPT=/usr/local/bin/backup.sh
DATA=/srv/appdata
CONTRACT=$DATA/contracts/2025-annual.pdf
MARKER=.devlab-check-$RANDOM$RANDOM
WORK=$(mktemp -d /var/tmp/devlab-check.XXXXXX)
export ANSWERS REPO PWFILE SCRIPT DATA CONTRACT MARKER WORK

cleanup() {
  rm -f "$DATA/$MARKER"
  rm -rf "$WORK"
}
trap cleanup EXIT

# restic as the check uses it: no cache in /root, no lock files in the repository.
r() { restic --no-cache --no-lock --password-file "$PWFILE" "$@" </dev/null; }
export -f r

HAVE_RESTIC=0
command -v restic >/dev/null && HAVE_RESTIC=1
[ "$HAVE_RESTIC" = 1 ] || info "restic is not installed (sudo apt install restic)"

check "the restic repository /backup/restic opens with the password in /root/.restic-password" \
  'r -r "$REPO" cat config >/dev/null'
check "/root/.restic-password belongs to root and nobody else can read it (mode 600)" \
  'test -f "$PWFILE" && test -s "$PWFILE" && test "$(stat -c %u "$PWFILE")" = 0 \
    && test $((8#$(stat -c %a "$PWFILE") & 8#077)) -eq 0'

# --- cron -------------------------------------------------------------------------------------
# cron skips files in /etc/cron.d whose name has other characters than letters, digits, - and _,
# that aren't root's, that others can write to, or whose last line has no newline.
cron_file_ok() {
  local f=$1 base=${1##*/}
  if [ "$f" != /etc/crontab ] && ! [[ $base =~ ^[A-Za-z0-9_-]+$ ]]; then return 1; fi
  [ "$(stat -L -c %u "$f")" = 0 ] || return 1
  [ $((8#$(stat -L -c %a "$f") & 8#022)) -eq 0 ] || return 1
  [ -z "$(tail -c 1 "$f")" ]
}
# Every job cron runs, as "minute hour day month weekday user command".
cron_jobs() {
  local f
  crontab -u root -l 2>/dev/null |
    awk '/^[[:space:]]*(#|$)/ {next} $1 ~ /=/ {next} {$5 = $5 " root"; print}'
  for f in /etc/crontab /etc/cron.d/*; do
    if [ -f "$f" ] && cron_file_ok "$f"; then
      awk '/^[[:space:]]*(#|$)/ {next} $1 ~ /=/ {next} {print}' "$f"
    fi
  done
}
backup_cron_ok() {
  systemctl is-active --quiet cron || return 1
  cron_jobs | awk '$1 ~ /^0*30$/ && $2 ~ /^0*2$/ && $3 == "*" && $4 == "*" && $5 == "*" \
    && $6 == "root" && index($0, "/usr/local/bin/backup.sh") {found = 1} END {exit !found}'
}
export -f cron_file_ok cron_jobs backup_cron_ok
check "cron runs /usr/local/bin/backup.sh as root every day at 02:30" 'backup_cron_ok'
if ! backup_cron_ok; then
  systemctl is-active --quiet cron || info "the cron service isn't running (sudo systemctl enable --now cron)"
  cron_jobs | grep 'backup\.sh' | while read -r line; do
    info "devlab found this cron job: \"$line\" (minute hour day month weekday user command); every day at 02:30 is 30 2 * * *, run by root"
  done
  for f in /etc/cron.d/*; do
    if [ -f "$f" ] && ! cron_file_ok "$f" && grep -q 'backup\.sh' "$f"; then
      info "cron ignores $f: a file there needs a name of letters, digits, - and _ only (no dot), must belong to root, not be writable by others, and end with a newline"
    fi
  done
  if crontab -u learner -l 2>/dev/null | grep -q 'backup\.sh'; then
    info "learner's own crontab runs backup.sh as learner, who can't read /root/.restic-password; use root's crontab (sudo crontab -e)"
  fi
fi

# --- the test runs ----------------------------------------------------------------------------
# What every cron gives a root job: HOME, LOGNAME, SHELL, PATH=/usr/bin:/bin, no stdin.
CRON_ENV=(env -i HOME=/root LOGNAME=root SHELL=/bin/sh PATH=/usr/bin:/bin)
RUN_RC=  FAIL_RC=  NEW_SNAP=  MARKER_PATH=  RESTORED=0  SAW_RESTIC=0
CAN_RUN=0
if [ ! -x "$SCRIPT" ]; then
  info "$SCRIPT is missing or not executable (sudo chmod +x $SCRIPT)"
elif [ "$HAVE_RESTIC" != 1 ] || [ ! -f "$REPO/config" ]; then
  info "the check runs backup.sh only once there is a repository at $REPO"
elif ! r -r "$REPO" cat config >/dev/null 2>&1; then
  info "the check runs backup.sh only once $REPO opens with the password in $PWFILE"
else
  CAN_RUN=1
fi

if [ "$CAN_RUN" = 1 ]; then
  RESTIC_BIN=$(readlink -f "$(command -v restic)")
  export RESTIC_BIN
  head -c 4096 /dev/urandom >"$DATA/$MARKER"
  cp -a "$REPO" "$WORK/repo"
  r -r "$WORK/repo" snapshots --json 2>/dev/null | jq -r '.[].id' | sort >"$WORK/before"
  : >"$WORK/restic.real"
  : >"$WORK/calls"
  cat >"$WORK/restic-wrapper" <<EOF
#!/bin/sh
printf '%s\n' "\$*" >>"$WORK/calls"
exec "$WORK/restic.real" "\$@"
EOF
  chmod 755 "$WORK/restic-wrapper"
  mkdir -p /root/.cache

  # Run 1: the real thing, on a copy of the repository.
  unshare --mount --propagation private /bin/bash -c '
    set -e
    mount --bind "$WORK/repo" "$REPO"
    mount -t tmpfs -o size=64m,mode=700 devlab-cache /root/.cache
    mount --bind "$RESTIC_BIN" "$WORK/restic.real"
    mount --bind "$WORK/restic-wrapper" "$RESTIC_BIN"
    touch "$WORK/ready1"
    cd /root
    exec timeout 90 "$@" "$SCRIPT" </dev/null
  ' _ "${CRON_ENV[@]}" >"$WORK/run1.out" 2>&1
  RUN_RC=$?
  [ -e "$WORK/ready1" ] || info "devlab could not prepare the test run of backup.sh"
  [ -s "$WORK/calls" ] && SAW_RESTIC=1

  # The snapshots the run added; the one with the marker is restored and compared.
  r -r "$WORK/repo" snapshots --json 2>/dev/null | jq -r '.[].id' | sort >"$WORK/after"
  for id in $(comm -13 "$WORK/before" "$WORK/after"); do
    MARKER_PATH=$(r -r "$WORK/repo" ls "$id" 2>/dev/null |
      awk -v m="/$MARKER" 'substr($0, length($0) - length(m) + 1) == m {print; exit}')
    if [ -n "$MARKER_PATH" ]; then
      NEW_SNAP=$id
      break
    fi
  done
  if [ -n "$NEW_SNAP" ] &&
    r -r "$WORK/repo" restore "$NEW_SNAP" --target "$WORK/restore" --include "$MARKER_PATH" \
      >/dev/null 2>&1 &&
    cmp -s "$WORK/restore$MARKER_PATH" "$DATA/$MARKER"; then
    RESTORED=1
  fi

  # Run 2: the repository is gone (an empty read-only folder in its place).
  unshare --mount --propagation private /bin/bash -c '
    set -e
    mount -t tmpfs -o ro,size=1m devlab-empty "$REPO"
    mount -t tmpfs -o size=64m,mode=700 devlab-cache /root/.cache
    touch "$WORK/ready2"
    cd /root
    exec timeout 90 "$@" "$SCRIPT" </dev/null
  ' _ "${CRON_ENV[@]}" >"$WORK/run2.out" 2>&1
  FAIL_RC=$?
  [ -e "$WORK/ready2" ] || FAIL_RC=
fi
export RUN_RC FAIL_RC NEW_SNAP RESTORED CAN_RUN

check "backup.sh, run like a cron job (env -i, PATH=/usr/bin:/bin, no input), exits with 0" \
  'test "$RUN_RC" = 0'
if [ -n "$RUN_RC" ] && [ "$RUN_RC" != 0 ]; then
  info "backup.sh exited with $RUN_RC; its last lines: $(tail -n 3 "$WORK/run1.out" | tr '\n' ' ')"
fi
check "that run added a snapshot to /backup/restic that holds a file the check had just created in /srv/appdata" \
  'test -n "$NEW_SNAP"'
check "restoring that file from the new snapshot gives back the same bytes" 'test "$RESTORED" = 1'

# restic forget with the policy (either way of writing the options), and a prune: --prune, or a
# separate "restic prune".
forget_ok() {
  awk '
    / forget( |$)|^forget( |$)/ {
      line = " " $0 " "
      daily = line ~ / (--keep-daily[ =]|-d ?)7 /
      weekly = line ~ / (--keep-weekly[ =]|-w ?)4 /
      if (daily && weekly) { policy = 1; if (line ~ / --prune /) prune = 1 }
    }
    / prune( |$)|^prune( |$)/ { prune = 1 }
    END { exit !(policy && prune) }' "$WORK/calls"
}
export -f forget_ok
FORGET_NOTE=""
if [ "$CAN_RUN" = 1 ] && [ "$RUN_RC" != 0 ] && ! forget_ok; then
  FORGET_NOTE=" (not seen: backup.sh stopped with an error before that)"
fi
check "backup.sh runs restic forget --keep-daily 7 --keep-weekly 4 and prunes the repository$FORGET_NOTE" \
  'test "$CAN_RUN" = 1 && forget_ok'
if [ "$CAN_RUN" = 1 ] && [ "$SAW_RESTIC" = 0 ]; then
  info "devlab saw backup.sh run no restic command at all"
elif [ "$CAN_RUN" = 1 ] && ! forget_ok; then
  info "the restic commands backup.sh ran: $(paste -sd ';' "$WORK/calls" | sed 's/;/; /g')"
fi
check "backup.sh exits with an error code when the backup fails (the check hides the repository from it)" \
  'test -n "$FAIL_RC" && test "$FAIL_RC" != 0'

# --- the lost contract ------------------------------------------------------------------------
check "contracts/2025-annual.pdf is back in /srv/appdata, the signed version from the old backups (SHA-256)" \
  'test "$(sha256sum <"$CONTRACT" | cut -d" " -f1)" = "$(cat "$ANSWERS/contract-signed.sha256")"'
if [ -f "$CONTRACT" ]; then
  if [ "$(sha256sum <"$CONTRACT" | cut -d' ' -f1)" = "$(cat "$ANSWERS/contract-draft.sha256")" ]; then
    info "the restored contract is the December draft; the old repository has a newer version of it"
  fi
fi

trap - EXIT
cleanup
finish
