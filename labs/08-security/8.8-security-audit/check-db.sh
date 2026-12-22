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
source /opt/devlab/lib/peer.sh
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
# cron_vars <text>: the NAME=value lines of the cron file whose job has this text, as cron sets them.
cron_vars() {
  local f
  for f in /etc/crontab /etc/cron.d/* /var/spool/cron/crontabs/*; do
    [[ $f != /etc/cron.d/* || ${f##*/} =~ ^[A-Za-z0-9_-]+$ ]] || continue
    grep -qE "^[^#]*$1" "$f" 2>/dev/null || continue
    sed -nE "s/^[[:space:]]*([A-Za-z_][A-Za-z_0-9]*)[[:space:]]*=[[:space:]]*[\"']?([^\"']*)[\"']?[[:space:]]*\$/\1=\2/p" "$f"
    return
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
# only_root <file>: root owns the file and every folder on its way, and no other group may write there.
only_root() {
  local f owner group mode
  f=$(realpath "$1")
  while true; do
    read -r owner group mode < <(stat -c '%u %g %a' "$f")
    [ "$owner" = 0 ] || return 1
    # A folder with the sticky bit: only a file's owner can replace it.
    [ "$group" = 0 ] || [ -k "$f" ] || [ $((8#$mode & 8#20)) = 0 ] || return 1
    [ "$f" != / ] || return 0
    f=$(dirname "$f")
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
# What root's jobs start: nobody else's file either.
NOT_ROOTS=
while read -r f; do
  [ -f "$f" ] || continue
  # What the kernel shows as files belongs to nobody in this sense.
  [[ "$f" != /proc/* && "$f" != /sys/* && "$f" != /dev/* ]] || continue
  only_root "$f" || NOT_ROOTS="$NOT_ROOTS $f"
done < <({
  # (Not the log that a job writes to: >>/var/log/...)
  grep '^root ' "$WORK/cron" | cut -d' ' -f2- | sed -E 's/>>?[[:space:]]*[^[:space:]]+//g' | grep -oE '/[A-Za-z0-9_./+-]+'
  grep -qE '^root (.* )?shop-backup( |$)' "$WORK/cron" && command -v shop-backup
  while read -r unit command; do
    [[ "$(systemctl show -p User --value "$unit" 2>/dev/null)" =~ ^(root)?$ ]] && grep -oE '/[A-Za-z0-9_./+-]+' <<<"$command"
  done <"$WORK/timers"
} | sort -u)
JOBS_OK=0
[ -s "$WORK/cron" ] && [ -z "$OPEN$NOT_ROOTS" ] && JOBS_OK=1
check "on db, only root can change what root's scheduled jobs run (tried as the user nobody)" "[ $JOBS_OK = 1 ]"
if [ -n "$OPEN" ]; then
  info "nobody, a user without any rights, can change or replace:$OPEN"
elif [ -n "$NOT_ROOTS" ]; then
  info "somebody else than root owns it, or a folder on its way, or may write there with a group:$NOT_ROOTS"
fi

# --- the nightly backup still works --------------------------------------------------------------
# (Whole or not at all: the trap deletes what isn't in this list.)
find "$BACKUPS" -type f >"$WORK/list" 2>/dev/null
mv "$WORK/list" "$WORK/before"
# (A pattern file that is empty would match no line, which is right: then every file is new.)
touch "$WORK/stamp"
sleep 1
RAN=0
JOB=$(grep -m 1 'shop-backup' "$WORK/cron")
TIMER=$(grep -m 1 'shop-backup' "$WORK/timers")
if [ -n "$JOB" ]; then
  # With the few variables that cron gives a job, and those from its file.
  mapfile -t VARS < <(cron_vars shop-backup)
  JOB_SHELL=/bin/sh
  for v in "${VARS[@]}"; do [[ "$v" != SHELL=/* ]] || JOB_SHELL=${v#SHELL=}; done
  (cd / && timeout 60 runuser -u "${JOB%% *}" -- env -i PATH=/usr/bin:/bin SHELL=/bin/sh "${VARS[@]}" "$JOB_SHELL" -c "${JOB#* }") \
    >/dev/null 2>&1 && RAN=1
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
CRON=1
if [ -n "$JOB" ] && ! { systemctl is-active --quiet cron && [ "$(systemctl is-enabled cron 2>/dev/null)" = enabled ]; }; then
  CRON=0
fi
check "the nightly backup is still planned and works: the check started its job, and a new backup with the products is in $BACKUPS" \
  "[ $GOOD = 1 ] && [ $CRON = 1 ]"
if [ "$CRON" = 0 ]; then
  info "cron itself doesn't run, or doesn't start at boot, so nobody starts the job: systemctl status cron"
elif [ -z "$JOB$TIMER" ]; then
  info "no cron job or timer runs shop-backup any more"
elif [ "$RAN" = 0 ]; then
  info "the job ends with an error. Its command: $(cut -d' ' -f2- <<<"${JOB:-$TIMER}")"
elif [ "$GOOD" = 0 ]; then
  info "the job ran, but there is no new backup with the products in $BACKUPS"
fi

# --- the firewall's list ---------------------------------------------------------------------------
# lb tries the port, but only over IPv4 and only as lb. A rule that lets others in, over IPv6 or from
# another address, doesn't show there. An interface of its own (a tunnel) is fine.
NET=$(ip -o route show default | sed -nE 's/.* dev ([^ ]+).*/\1/p' | head -n 1)
WEB1=$(devlab_peer_ip web1 2>/dev/null) || WEB1=""
# covers_5432 <first column of ufw status>
covers_5432() {
  local to=$1 part
  if [[ "$to" = *" on "* ]]; then
    [ "${to##* on }" = "$NET" ] || return 1
    to=${to% on *}
  fi
  to=${to% (v6)}
  case "$to" in */udp | OpenSSH) return 1 ;; Anywhere | *[Pp]ostgre*) return 0 ;; esac
  for part in $(tr ',' ' ' <<<"${to%%/*}"); do
    if [[ "$part" =~ ^([0-9]+)(:([0-9]+))?$ ]] && [ "${BASH_REMATCH[1]}" -le 5432 ] &&
      [ "${BASH_REMATCH[3]:-${BASH_REMATCH[1]}}" -ge 5432 ]; then return 0; fi
  done
  return 1
}
WIDE=
while IFS='|' read -r to action from; do
  [[ "$action" =~ ^(ALLOW|LIMIT)( IN)?$ ]] || continue
  covers_5432 "$to" || continue
  [ -n "$WEB1" ] && [ "${from%/32}" = "$WEB1" ] || WIDE="$WIDE; $to from $from"
done < <(ufw status 2>/dev/null | sed -E 's/[[:space:]]*#.*$//; s/[[:space:]]+$//; s/[[:space:]]{2,}/|/g')
NARROW=0
[ -z "$WIDE" ] && NARROW=1
check "no rule of db's firewall opens PostgreSQL to anybody but web1, also not for IPv6" "[ $NARROW = 1 ]"
[ -z "$WIDE" ] || info "sudo ufw status numbered shows it: ${WIDE#; }. web1 is ${WEB1:-not found (Start machines)} today. A rule can be there twice, once for IPv4 and once for (v6)"
if [[ "$(devlab_pg_sql "select count(*) from pg_hba_file_rules where type like 'host%' and (address = 'all' or netmask = '0.0.0.0')" 2>/dev/null)" =~ ^[1-9] ]]; then
  info "pg_hba.conf still takes logins from every address. The firewall is the first wall; a second one behind it is better"
fi

# --- there on purpose -----------------------------------------------------------------------------
EXPORTER=0
curl -fs -m 5 http://127.0.0.1:9187/metrics 2>/dev/null | grep '^pg_up ' >/dev/null &&
  [ "$(systemctl is-enabled db-exporter 2>/dev/null)" = enabled ] && EXPORTER=1
check "the monitoring still gets its numbers on db (127.0.0.1:9187, also after a restart)" "[ $EXPORTER = 1 ]"
audit_ssh_line db
audit_keep_line db
finish
