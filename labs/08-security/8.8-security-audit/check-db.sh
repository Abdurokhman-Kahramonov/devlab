#!/usr/bin/env bash
# Lab 8.8 check on db (lb and web1 come next). It restarts PostgreSQL, so only what is on disk
# counts; then the data, the files that scheduled jobs run (tried as the user nobody: can they be
# changed?), one real run of the nightly backup, and what is there on purpose. The backup this check
# makes is removed again (trap). Whether others reach PostgreSQL is tried from lb. Check can be
# clicked again.
# shellcheck source=/dev/null
source /opt/devlab/lib/check.sh
# shellcheck source=/dev/null
source /opt/devlab/lib/postgres.sh
# shellcheck source=/dev/null
if ! source files/audit-lib.sh 2>/dev/null || [ ! -s "$AUDIT_STATE/products" ]; then
  check "devlab's notes from setup are on db (click Reset to make them again)" 'false'
  finish
fi

BACKUPS=/var/backups/shop
WORK=$(mktemp -d)
cleanup() {
  # Backups that weren't there before this check.
  if [ -f "$WORK/before" ]; then
    find "$BACKUPS" -type f 2>/dev/null | grep -vxFf "$WORK/before" | while read -r f; do rm -f "$f"; done
  fi
  rm -rf "$WORK"
}
trap cleanup EXIT

# --- PostgreSQL and the data ---------------------------------------------------------------------
systemctl daemon-reload
RUNNING=0
if devlab_pg_wait 5 2>/dev/null; then
  systemctl restart postgresql >/dev/null 2>&1
  devlab_pg_wait 60 2>/dev/null && [ "$(systemctl is-enabled postgresql 2>/dev/null)" = enabled ] && RUNNING=1
fi
check "PostgreSQL on db runs and starts at boot (the check restarted it)" "[ $RUNNING = 1 ]"
# Every product from before the audit, with its name and price. More products, and a stock that
# changed because somebody bought something, are fine.
MISSING=all
if devlab_pg_sql -d shop "select id || '|' || name || '|' || price_cents from products" >"$WORK/now" 2>/dev/null; then
  MISSING=$(comm -23 <(sort "$AUDIT_STATE/products") <(sort "$WORK/now") | wc -l)
fi
check "the shop's products are all still in the database" "[ '$MISSING' = 0 ]"
[ "$MISSING" = 0 ] || info "missing or changed products: $MISSING"

# --- scheduled jobs --------------------------------------------------------------------------------
# cron_jobs: "<user> <command>" for each cron job. cron ignores files in /etc/cron.d with a dot.
cron_jobs() {
  local f
  for f in /etc/crontab /etc/cron.d/* /var/spool/cron/crontabs/*; do
    [ -f "$f" ] || continue
    [[ $f != /etc/cron.d/* || ${f##*/} =~ ^[A-Za-z0-9_-]+$ ]] || continue
    awk -v owner="$([[ $f == /var/spool/* ]] && echo "${f##*/}")" '
      /^[[:space:]]*(#|$)/ || /^[[:space:]]*[A-Za-z_][A-Za-z_0-9]*[[:space:]]*=/ {next}
      {
        n = ($1 ~ /^@/) ? 2 : 6
        user = owner
        if (user == "") user = $(n++)
        cmd = ""
        for (i = n; i <= NF; i++) cmd = cmd (i > n ? " " : "") $i
        if (cmd != "") print user, cmd
      }' "$f"
  done
}
# timer_jobs: "<service> <command>" for each timer that is on.
timer_jobs() {
  local t s
  for t in $(systemctl list-unit-files --type=timer --state=enabled --no-legend 2>/dev/null | awk '{print $1}'); do
    [[ $t != *@.timer ]] || continue
    s=$(systemctl show -p Unit --value "$t" 2>/dev/null)
    [ -z "$s" ] || echo "$s $(systemctl show -p ExecStart --value "$s" 2>/dev/null | sed -n 's/.*argv\[\]=\([^;]*\) ;.*/\1/p' | xargs)"
  done
}
cron_jobs >"$WORK/cron"
timer_jobs >"$WORK/timers"

# anybody_can_change <file>: nobody can write the file, or a folder on its way (and so put another
# file in its place). Writing is really tried, but nothing is written.
# shellcheck disable=SC2016 # $1 expands in the inner bash, on purpose
anybody_can_change() {
  local d
  runuser -u nobody -- bash -c ': >>"$1"' _ "$1" 2>/dev/null && return 0
  d=$(dirname "$1")
  while true; do
    # In a folder with the sticky bit (/tmp), only a file's owner can replace it.
    [ -k "$d" ] || ! runuser -u nobody -- test -w "$d" || return 0
    [ "$d" != / ] || return 1
    d=$(dirname "$d")
  done
}
OPEN=
while read -r f; do
  [ -f "$f" ] || continue
  if anybody_can_change "$f" || anybody_can_change "$(realpath "$f")"; then OPEN="$OPEN $f"; fi
done < <({
  # Every absolute path in a job's command, and the files that run-parts runs.
  cat "$WORK/cron" "$WORK/timers" | cut -d' ' -f2- | grep -oE '/[A-Za-z0-9_./+-]+'
  # shop-backup without its folder: the one that is found first.
  cat "$WORK/cron" "$WORK/timers" | grep -qE ' shop-backup( |$)' && command -v shop-backup
  find /etc/crontab /etc/cron.* /var/spool/cron/crontabs -type f 2>/dev/null
} | sort -u)
JOBS_OK=0
[ -s "$WORK/cron" ] && [ -z "$OPEN" ] && JOBS_OK=1
check "no scheduled job on db runs a file that everybody can change (tried as the user nobody)" "[ $JOBS_OK = 1 ]"
[ -z "$OPEN" ] || info "nobody, a user without any rights, can change or replace:$OPEN"

# --- the nightly backup still works --------------------------------------------------------------
find "$BACKUPS" -type f >"$WORK/before" 2>/dev/null
# (A pattern file that is empty would match no line, which is right: then every file is new.)
touch "$WORK/stamp"
sleep 1
RAN=0
JOB=$(grep -m 1 'shop-backup' "$WORK/cron")
TIMER=$(grep -m 1 'shop-backup' "$WORK/timers")
if [ -n "$JOB" ]; then
  # With the few variables that cron gives a job.
  (cd / && timeout 60 runuser -u "${JOB%% *}" -- env -i PATH=/usr/bin:/bin SHELL=/bin/sh /bin/sh -c "${JOB#* }") \
    >/dev/null 2>&1 && systemctl is-active --quiet cron && RAN=1
elif [ -n "$TIMER" ]; then
  timeout 60 systemctl start "${TIMER%% *}" >/dev/null 2>&1 && RAN=1
fi
GOOD=0
GIFT=$(grep -o 'Gift card [0-9a-f]*' "$AUDIT_STATE/products")
if [ "$RAN" = 1 ]; then
  while read -r f; do
    if zcat -f "$f" 2>/dev/null | grep -F "$GIFT" >/dev/null; then GOOD=1; fi
  done < <(find "$BACKUPS" -type f -newer "$WORK/stamp" 2>/dev/null)
fi
check "the nightly backup is still planned and works: the check started its job, and a new backup with the products is in $BACKUPS" \
  "[ $GOOD = 1 ]"
if [ -z "$JOB$TIMER" ]; then
  info "no cron job or timer runs shop-backup any more"
elif [ "$RAN" = 0 ]; then
  info "the job ends with an error. Its command: $(cut -d' ' -f2- <<<"${JOB:-$TIMER}")"
elif [ "$GOOD" = 0 ]; then
  info "the job ran, but there is no new backup with the products in $BACKUPS"
fi

# --- there on purpose -----------------------------------------------------------------------------
EXPORTER=0
curl -fs -m 5 http://127.0.0.1:9187/metrics 2>/dev/null | grep '^pg_up ' >/dev/null &&
  [ "$(systemctl is-enabled db-exporter 2>/dev/null)" = enabled ] && EXPORTER=1
check "the monitoring still gets its numbers on db (127.0.0.1:9187, also after a restart)" "[ $EXPORTER = 1 ]"
audit_keep_line db
finish
