#!/usr/bin/env bash
# Lab 2.9 check (web1). It runs the learner's /usr/local/bin/deploy as root, the way `sudo deploy`
# typed in the learner's terminal does (sudo's PATH and SUDO_* variables, nothing from a shell, no
# keyboard input), under strace (one trace file per process) to see how `current` is replaced.
# Each step starts from a release the check sets up itself, so one mistake fails only its lines:
#   1. from 1.0.0: deploy 1.1.0 (a good release);
#   2. from 1.1.0: deploy 1.2.0 (it runs, but /health answers 503) must go back to 1.1.0;
#   3. from 1.0.0: deploy 1.2.0 must go back to 1.0.0 (where current pointed, not "the newest
#      older release");
#   4. from a healthy release: deploy 9.9.9 (no such release) and deploy without a version.
# The EXIT trap puts /opt/hello/current and the running release back as they were, so Check can be
# clicked again. The deploy runs write to /var/log/deploy.log through the learner's script; those
# lines stay (an INFO line says how many).
# shellcheck source=/dev/null
source /opt/devlab/lib/check.sh

LAB=2.9-deploy-rollback
STATE=/var/lib/devlab/$LAB
APP=/opt/hello
CURRENT=$APP/current
DEPLOY=/usr/local/bin/deploy
LOG=/var/log/deploy.log
SUDO_PATH=/usr/local/sbin:/usr/local/bin:/usr/sbin:/usr/bin:/sbin:/bin:/snap/bin
LEARNER_UID=$(id -u learner 2>/dev/null || echo 1000)
LEARNER_GID=$(id -g learner 2>/dev/null || echo 1000)

install -d -m 700 "$STATE"
rm -rf "$STATE"/check.* # work folders of a check that was killed before its trap ran
WORK=$(mktemp -d -p "$STATE" check.XXXXXX)

# --- what runs -----------------------------------------------------------------------------------
healthy() { curl -fs -m 3 http://127.0.0.1:8080/health 2>/dev/null | grep -q UP; }
main_pid() { systemctl show -p MainPID --value hello.service 2>/dev/null; }
# The release a process was started from: setup appended "hello-release X.Y.Z" to the programs of
# 1.0.0 and 1.1.0. "other" for anything else (1.2.0 runs as python3), "none" for no process.
version_of() {
  local pid=$1 marker
  if [ "${pid:-0}" = 0 ] || [ ! -e "/proc/$pid/exe" ]; then
    echo none
    return
  fi
  marker=$(tail -c 64 "/proc/$pid/exe" 2>/dev/null | grep -ao 'hello-release [0-9.]*' | tail -n 1)
  if [ -n "$marker" ]; then echo "${marker#hello-release }"; else echo other; fi
}
# systemd forks, then runs its own helper, then the program: wait (up to 2 s) until PID runs the
# program, then print its release. Judges the process that was main right when deploy returned.
settled_version() {
  local pid=$1 exe
  for _ in $(seq 20); do
    exe=$(readlink "/proc/$pid/exe" 2>/dev/null) || break
    case "$exe" in
      */systemd | */systemd-executor) sleep 0.1 ;;
      *) break ;;
    esac
  done
  version_of "$pid"
}
running() { version_of "$(main_pid)"; }
# Words for INFO lines.
say_version() {
  case "$1" in
    none) echo "no program (hello.service wasn't running)" ;;
    other) echo "a program that isn't 1.0.0 or 1.1.0 (1.2.0 runs as python3)" ;;
    *) echo "the $1 program" ;;
  esac
}
describe_current() {
  if [ -L "$CURRENT" ]; then
    echo "a symlink to $(readlink "$CURRENT")"
  elif [ -d "$CURRENT" ]; then
    echo "a folder, not a symlink"
  elif [ -e "$CURRENT" ]; then
    echo "a file, not a symlink"
  else
    echo "missing"
  fi
}
points_to() { [ -L "$CURRENT" ] && [ "$(readlink -f "$CURRENT")" = "$APP/releases/$1" ]; }
healthy_within() {
  local deadline=$((SECONDS + $1))
  while true; do
    healthy && return 0
    [ "$SECONDS" -lt "$deadline" ] || return 1
    sleep 0.5
  done
}

# --- what the check changes, and how it puts it back ---------------------------------------------
# "activating" counts as running: a release that crash-loops is restarted by the trap, so it goes
# on crash-looping as before. A service that was stopped or failed is left stopped.
ORIG_STATE=$(systemctl is-active hello.service 2>/dev/null)
ORIG_ACTIVE=0
case "$ORIG_STATE" in active | activating | reloading) ORIG_ACTIVE=1 ;; esac
ORIG_RUNNING=$(running)
ORIG_KIND='none'
ORIG_LINK=""
if [ -L "$CURRENT" ]; then
  ORIG_KIND='link'
  ORIG_LINK=$(readlink "$CURRENT")
elif [ -e "$CURRENT" ]; then
  ORIG_KIND='moved' # a folder or file (an earlier deploy copied it): kept aside, put back at the end
fi
SAVED=$STATE/current-saved
# A folder kept aside by an earlier check that was killed before its trap ran: never put it over
# today's current. Keep it under another name and say where it is.
if [ -e "$SAVED" ]; then
  STALE=$SAVED.stale-$(date +%Y%m%d-%H%M%S)
  mv -T "$SAVED" "$STALE"
  info "an earlier check was stopped before it could put back the folder current was then; it is kept as $STALE"
fi
TOUCHED=0

# Points current at TARGET (written as given) without a moment where it is missing.
switch_link() {
  ln -sfn -- "$1" "$APP/.current-devlab" && mv -T "$APP/.current-devlab" "$CURRENT"
}
# Makes current a symlink to releases/VERSION, restarts hello, waits up to 30 s for it to answer.
start_release() {
  if [ -e "$CURRENT" ] && [ ! -L "$CURRENT" ]; then
    if [ "$ORIG_KIND" = moved ] && [ ! -e "$SAVED" ]; then
      mv -T "$CURRENT" "$SAVED" || return 1
    else
      rm -rf "$CURRENT" # a copy the learner's deploy made during this check
    fi
  fi
  switch_link "$APP/releases/$1" || return 1
  systemctl reset-failed hello.service >/dev/null 2>&1
  systemctl restart hello.service >/dev/null 2>&1 || return 1
  local deadline=$((SECONDS + 30))
  while [ "$SECONDS" -lt "$deadline" ]; do
    if [ "$(running)" = "$1" ] && healthy; then return 0; fi
    sleep 0.5
  done
  return 1
}
restore() {
  local version
  [ "$TOUCHED" = 1 ] || {
    rm -rf "$WORK"
    return 0
  }
  # The release that ran before: start it first (from its own link), then put current back as it
  # was, which may point somewhere else (a switch without a restart).
  if [ "$ORIG_ACTIVE" = 1 ] && [[ $ORIG_RUNNING =~ ^[0-9.]+$ ]]; then
    if [ "$(running)" != "$ORIG_RUNNING" ] || ! healthy; then
      start_release "$ORIG_RUNNING" >/dev/null 2>&1 \
        || info "devlab could not start release $ORIG_RUNNING again after the check (hello.service: $(systemctl is-active hello.service))"
    fi
  fi
  # A folder deploy copied during the check goes; the learner's own folder (kept aside, or never
  # moved because the first switch failed) is never deleted.
  if [ -e "$CURRENT" ] && [ ! -L "$CURRENT" ] && { [ "$ORIG_KIND" != moved ] || [ -e "$SAVED" ]; }; then
    rm -rf "$CURRENT"
  fi
  case "$ORIG_KIND" in
    link) [ "$(readlink "$CURRENT" 2>/dev/null)" = "$ORIG_LINK" ] || switch_link "$ORIG_LINK" ;;
    moved)
      if [ -e "$SAVED" ]; then
        rm -f "$CURRENT"
        mv -T "$SAVED" "$CURRENT"
      fi
      ;;
    none) rm -f "$CURRENT" ;;
  esac
  rm -f "$APP/.current-devlab"
  if [ "$ORIG_ACTIVE" = 1 ]; then
    version=$(running)
    if ! systemctl is-active --quiet hello.service || ! [[ $ORIG_RUNNING =~ ^[0-9.]+$ ]]; then
      systemctl reset-failed hello.service >/dev/null 2>&1
      systemctl restart hello.service >/dev/null 2>&1 || true
    elif [ "$version" != "$ORIG_RUNNING" ]; then
      info "hello runs $version after the check, not $ORIG_RUNNING as before it"
    fi
  else
    systemctl stop hello.service >/dev/null 2>&1 || true
  fi
  rm -rf "$WORK"
}
trap restore EXIT
trap 'exit 1' TERM HUP INT

# --- running deploy ------------------------------------------------------------------------------
# -ff -o: one trace file per process (NAME.trace.PID), so no call is split over two lines.
TRACE=()
if command -v strace >/dev/null; then
  TRACE=(strace -ff -qq -s 256 -e 'trace=unlink,unlinkat,rmdir,rename,renameat,renameat2')
fi
# run_deploy NAME LIMIT [ARGS…]: sets RC (exit code), TOOK (whole seconds), TIMED_OUT (1 when the
# check had to stop it), PID_AFTER (hello's main process right when deploy returned); deploy's
# output in $WORK/NAME.out, the traces in $WORK/NAME.trace.*, the bytes it added to the log in
# $WORK/NAME.log. The variables are the ones sudo sets for `sudo deploy …` typed by learner.
run_deploy() {
  local name=$1 limit=$2 before start end ms trace=()
  shift 2
  before=$(stat -c %s "$LOG" 2>/dev/null || echo 0)
  [ "${#TRACE[@]}" = 0 ] || trace=("${TRACE[@]}" -o "$WORK/$name.trace")
  start=$(date +%s%N)
  (cd / && timeout -k 5 "$limit" "${trace[@]}" env -i PATH="$SUDO_PATH" HOME=/root \
    LOGNAME=root USER=root SHELL=/bin/bash MAIL=/var/mail/root LANG=C.UTF-8 TERM=dumb \
    SUDO_USER=learner SUDO_UID="$LEARNER_UID" SUDO_GID="$LEARNER_GID" \
    SUDO_COMMAND="$DEPLOY${*:+ $*}" "$DEPLOY" "$@" \
    </dev/null >"$WORK/$name.out" 2>&1)
  RC=$?
  end=$(date +%s%N)
  ms=$(((end - start) / 1000000))
  TOOK=$((ms / 1000))
  # Judged by the time, not the exit code: a script may exit 124 by itself (its own `timeout`).
  TIMED_OUT=0
  [ "$ms" -lt $((limit * 1000 - 300)) ] || TIMED_OUT=1
  PID_AFTER=$(main_pid)
  if [ "$(stat -c %s "$LOG" 2>/dev/null || echo 0)" -gt "$before" ]; then
    tail -c +"$((before + 1))" "$LOG" >"$WORK/$name.log" 2>/dev/null
  else
    : >"$WORK/$name.log"
  fi
}
said() { tail -n 2 "$WORK/$1.out" | tr '\n' ' ' | cut -c1-200; }
# The first call in the traces after which current was missing: a successful unlink/rmdir of it,
# or a rename that moves it away (RENAME_EXCHANGE swaps two names, so both still exist). Paths:
# /opt/hello/current (any directory fd: an absolute path ignores it), or a bare relative current
# from the current directory (AT_FDCWD: a script that did cd /opt/hello first).
ABS_RE='"/opt/hello/current/?"'
REL_RE='"(\./)?current/?"'
CUR_RE="($ABS_RE|$REL_RE)"
missing_current() {
  local f
  for f in "$@"; do
    [ -f "$f" ] || continue
    grep -hE "^(unlink|rmdir)\\($CUR_RE\\) = 0\$|^unlinkat\\(([^,]*, $ABS_RE|AT_FDCWD, $REL_RE), [^)]*\\) = 0\$|^rename\\($CUR_RE, .*\\) = 0\$|^renameat2?\\(([^,]*, $ABS_RE|AT_FDCWD, $REL_RE), .*\\) = 0\$" "$f" \
      | grep -v RENAME_EXCHANGE
  done | head -n 1 | cut -c1-160
}

# --- the checks ----------------------------------------------------------------------------------
LINES=("deploy 1.1.0 exits with 0"
  "after deploy 1.1.0, current is a symlink to releases/1.1.0"
  "after deploy 1.1.0, hello runs release 1.1.0 and /health answers UP"
  "deploy 1.2.0 exits with an error within 90 seconds"
  "from 1.1.0, deploy 1.2.0 goes back: current is a symlink to releases/1.1.0, and 1.1.0 runs and answers"
  "from 1.0.0, deploy 1.2.0 goes back to 1.0.0 (where current pointed before), and 1.0.0 runs and answers"
  "deploy 9.9.9 and deploy without a version exit with an error and change nothing"
  "deploy replaces current in one step (it is never missing)"
  "deploy writes a line to /var/log/deploy.log for every attempt")
if [ ! -f "$DEPLOY" ] || [ ! -x "$DEPLOY" ]; then
  check "/usr/local/bin/deploy exists and can be run" 'false'
  for line in "${LINES[@]}"; do
    check "$line (not checked: no deploy script yet)" 'false'
  done
  finish
fi
check "/usr/local/bin/deploy exists and can be run" 'true'
TOUCHED=1

# Releases changed since setup (for example 1.2.0 "fixed"): explained at the end.
CHANGED=""
if [ -f "$STATE/releases.sha256" ]; then
  CHANGED=$(cd / && sha256sum --quiet -c "$STATE/releases.sha256" 2>/dev/null | cut -d: -f1 | tr '\n' ' ')
fi

# 1. A good release, starting from 1.0.0.
if ! start_release 1.0.0; then
  info "devlab could not start release 1.0.0 to begin the test (hello.service is $(systemctl is-active hello.service)); was hello.service or /opt/hello/releases changed?"
fi
run_deploy good 90 1.1.0
GOOD_RC=$RC
GOOD_VERSION=$(settled_version "$PID_AFTER")
check "${LINES[0]}" "[ $GOOD_RC = 0 ]"
if [ "$GOOD_RC" != 0 ]; then
  info "deploy 1.1.0 exited with $GOOD_RC after ${TOOK} s; it said: $(said good)"
fi
GOOD_LINK=0
points_to 1.1.0 && GOOD_LINK=1
check "${LINES[1]}" "[ $GOOD_LINK = 1 ]"
[ "$GOOD_LINK" = 1 ] || info "after deploy 1.1.0, current is $(describe_current)"
GOOD_UP=0
healthy_within 3 && GOOD_UP=1
check "${LINES[2]}" "[ $GOOD_VERSION = 1.1.0 ] && [ $GOOD_UP = 1 ]"
if [ "$GOOD_VERSION" = 1.0.0 ]; then
  info "hello still ran the 1.0.0 program when deploy returned: a running program doesn't notice the switch until it is restarted"
elif [ "$GOOD_VERSION" != 1.1.0 ]; then
  info "when deploy 1.1.0 returned, hello ran $(say_version "$GOOD_VERSION")"
elif [ "$GOOD_UP" = 0 ]; then
  info "release 1.1.0 runs, but http://127.0.0.1:8080/health doesn't answer"
fi

# 2. and 3. The broken release, from 1.1.0 and from 1.0.0. bad_run NAME FROM: sets B_RC,
# B_TIMED_OUT, B_TOOK and B_BACK (1 when deploy went back to FROM: link, program, health).
bad_run() {
  local name=$1 from=$2 version up=0
  if ! points_to "$from" || [ "$(running)" != "$from" ] || ! healthy; then
    start_release "$from" || info "devlab could not start release $from before deploy 1.2.0 (hello.service is $(systemctl is-active hello.service))"
  fi
  run_deploy "$name" 90 1.2.0
  B_RC=$RC
  B_TIMED_OUT=$TIMED_OUT
  B_TOOK=$TOOK
  version=$(settled_version "$PID_AFTER")
  healthy_within 3 && up=1
  B_BACK=0
  if points_to "$from" && [ "$version" = "$from" ] && [ "$up" = 1 ]; then B_BACK=1; fi
  if ! points_to "$from"; then
    info "from $from, after deploy 1.2.0 current is $(describe_current)"
  elif [ "$version" != "$from" ]; then
    info "from $from, current points to $from again, but when deploy 1.2.0 returned hello ran $(say_version "$version") (restart after switching back)"
  elif [ "$up" = 0 ]; then
    info "from $from, $from runs again after deploy 1.2.0, but /health doesn't answer"
  fi
  if [ "$B_RC" = 0 ] && [ -n "$CHANGED" ]; then
    info "from $from, deploy 1.2.0 exited with 0 after $B_TOOK s: the release 1.2.0 was changed (see the last line)"
  elif [ "$B_RC" = 0 ] && points_to "$from"; then
    info "from $from, deploy 1.2.0 exited with 0 after $B_TOOK s, but current still points to $from: the switch didn't happen (mv without -T moves the new link into the folder current points to)"
  elif [ "$B_RC" = 0 ]; then
    info "from $from, deploy 1.2.0 exited with 0 after $B_TOOK s, but 1.2.0's /health answers 503 (the service is active: only /health shows it is broken; journalctl -u hello)"
  elif [ "$B_TIMED_OUT" = 1 ]; then
    info "from $from, deploy 1.2.0 was still running after 90 s and the check stopped it; wait for /health at most 30 s"
  fi
}
bad_run bad 1.1.0
BAD_RC=$B_RC
BAD_TIMED_OUT=$B_TIMED_OUT
BAD_BACK=$B_BACK
bad_run bad2 1.0.0
BAD2_RC=$B_RC
BAD2_TIMED_OUT=$B_TIMED_OUT
BAD2_BACK=$B_BACK
check "${LINES[3]}" \
  "[ $BAD_RC != 0 ] && [ $BAD_TIMED_OUT = 0 ] && [ $BAD2_RC != 0 ] && [ $BAD2_TIMED_OUT = 0 ]"
check "${LINES[4]}" "[ $BAD_BACK = 1 ]"
check "${LINES[5]}" "[ $BAD2_BACK = 1 ]"
if [ "$BAD2_BACK" = 0 ] && points_to 1.1.0; then
  info "from 1.0.0, deploy went back to 1.1.0: go back to the release current pointed to before the switch (not a remembered or computed one)"
fi

# 4. Unknown versions: nothing may change, not even a restart. From a healthy release (a broken
# one changes by itself).
R=$(running)
if ! [[ $R =~ ^1\.[01]\.0$ ]] || ! points_to "$R" || ! healthy; then
  start_release 1.1.0 || info "devlab could not start release 1.1.0 before deploy 9.9.9 (hello.service is $(systemctl is-active hello.service))"
fi
before_link=$(describe_current)
before_pid=$(main_pid)
run_deploy unknown 30 9.9.9
UNKNOWN_RC=$RC
UNKNOWN_TIMED_OUT=$TIMED_OUT
unknown_link=$(describe_current)
unknown_pid=$(main_pid)
run_deploy noarg 30
NOARG_RC=$RC
NOARG_TIMED_OUT=$TIMED_OUT
noarg_link=$(describe_current)
noarg_pid=$(main_pid)
UNCHANGED=1
if [ "$UNKNOWN_RC" = 0 ] || [ "$NOARG_RC" = 0 ] || [ "$UNKNOWN_TIMED_OUT" = 1 ] \
  || [ "$NOARG_TIMED_OUT" = 1 ]; then
  UNCHANGED=0
fi
if [ "$unknown_link" != "$before_link" ] || [ "$noarg_link" != "$before_link" ] \
  || [ "$unknown_pid" != "$before_pid" ] || [ "$noarg_pid" != "$before_pid" ]; then
  UNCHANGED=0
fi
check "${LINES[6]}" "[ $UNCHANGED = 1 ]"
[ "$UNKNOWN_RC" != 0 ] || info "deploy 9.9.9 exited with 0"
[ "$NOARG_RC" != 0 ] || info "deploy (no version) exited with 0"
if [ "$UNKNOWN_TIMED_OUT" = 1 ] || [ "$NOARG_TIMED_OUT" = 1 ]; then
  info "a deploy that should have been refused was still running after 30 s and the check stopped it"
fi
[ "$unknown_link" = "$before_link" ] || info "after deploy 9.9.9, current is $unknown_link (was $before_link)"
[ "$noarg_link" = "$unknown_link" ] || info "after deploy without a version, current is $noarg_link (was $unknown_link)"
if [ "$unknown_pid" != "$before_pid" ] || [ "$noarg_pid" != "$unknown_pid" ]; then
  info "hello.service was restarted (or stopped) by a deploy that should have been refused"
fi

# 5. How current was replaced (seen by strace in steps 1-3).
if [ "${#TRACE[@]}" = 0 ]; then
  check "${LINES[7]} (not checked: strace is missing on web1; click Reset)" 'false'
else
  MISSING_AT=$(missing_current "$WORK"/good.trace.* "$WORK"/bad.trace.* "$WORK"/bad2.trace.*)
  ATOMIC=1
  [ -z "$MISSING_AT" ] || ATOMIC=0
  check "${LINES[7]}" "[ $ATOMIC = 1 ]"
  [ -z "$MISSING_AT" ] || info "deploy removed or moved current away before the new one was in place, so for a moment there was none: $MISSING_AT"
fi

# 6. The log: each attempt adds at least one line that names the version.
MISSING=""
for pair in good:1.1.0 bad:1.2.0 bad2:1.2.0 unknown:9.9.9; do
  grep -qF "${pair#*:}" "$WORK/${pair%%:*}.log" || MISSING="$MISSING ${pair#*:}"
done
LOGGED=1
[ -z "$MISSING" ] || LOGGED=0
check "${LINES[8]}" "[ $LOGGED = 1 ]"
[ -z "$MISSING" ] || info "attempts without a new line in /var/log/deploy.log that names the version:$MISSING"
ADDED=$(cat "$WORK"/good.log "$WORK"/bad.log "$WORK"/bad2.log "$WORK"/unknown.log "$WORK"/noarg.log 2>/dev/null | wc -l)
info "the check's deploy runs added $ADDED line(s) to /var/log/deploy.log (they stay there: tail /var/log/deploy.log)"

if [ -n "$CHANGED" ]; then
  info "files in /opt/hello/releases changed since the lab started: $CHANGED(the check expects them as they were; Reset puts them back)"
fi
finish
