#!/usr/bin/env bash
# Lab 2.9 check (web1). It runs the learner's /usr/local/bin/deploy as root, the way `sudo deploy`
# does (sudo's PATH, no other variables, no stdin), under strace to see how `current` is replaced:
#   1. from release 1.0.0 (set up by the check): deploy 1.1.0 (a good release);
#   2. from 1.1.0 (set up by the check when step 1 didn't leave it): deploy 1.2.0 (crashes at start);
#   3. deploy 9.9.9 (no such release) and deploy without a version.
# The check starts each step from a known release itself, so one mistake fails only its own lines.
# The EXIT trap puts /opt/hello/current and the running release back as they were, so Check can be
# clicked again. Lines deploy wrote to /var/log/deploy.log stay: they are the script's own log.
# shellcheck source=/dev/null
source /opt/devlab/lib/check.sh

LAB=2.9-deploy-rollback
STATE=/var/lib/devlab/$LAB
APP=/opt/hello
CURRENT=$APP/current
DEPLOY=/usr/local/bin/deploy
LOG=/var/log/deploy.log
SUDO_PATH=/usr/local/sbin:/usr/local/bin:/usr/sbin:/usr/bin:/sbin:/bin:/snap/bin

install -d -m 700 "$STATE"
WORK=$(mktemp -d -p "$STATE" check.XXXXXX)

# --- what runs -----------------------------------------------------------------------------------
healthy() { curl -fs -m 3 http://127.0.0.1:8080/health 2>/dev/null | grep -q UP; }
main_pid() { systemctl show -p MainPID --value hello.service 2>/dev/null; }
# The release a process was started from: setup appended "hello-release X.Y.Z" to each good
# release's program. "other" for anything else (1.2.0 runs as bash), "none" for no process.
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
# current is release VERSION: a link to it, or a copied folder with its program (the symlink line
# already fails a copy; the rollback line judges only where it went back to).
holds() {
  points_to "$1" && return 0
  [ -d "$CURRENT" ] && [ ! -L "$CURRENT" ] \
    && tail -c 64 "$CURRENT/app" 2>/dev/null | grep -aq "hello-release $1"
}
healthy_within() {
  local deadline=$((SECONDS + $1))
  while true; do
    healthy && return 0
    [ "$SECONDS" -lt "$deadline" ] || return 1
    sleep 0.5
  done
}

# --- what the check changes, and how it puts it back ---------------------------------------------
ORIG_ACTIVE=0
systemctl is-active --quiet hello.service && ORIG_ACTIVE=1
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
TRACE=()
if command -v strace >/dev/null; then
  TRACE=(strace -f -qq -s 256 -e 'trace=unlink,unlinkat,rmdir,rename,renameat,renameat2')
fi
# run_deploy NAME LIMIT [ARGS…]: sets RC (exit code), TOOK (seconds), PID_AFTER (hello's main
# process right when deploy returned); deploy's output in $WORK/NAME.out, the system calls that
# removed or renamed files in $WORK/NAME.trace, the bytes it added to the log in $WORK/NAME.log.
run_deploy() {
  local name=$1 limit=$2 before start trace=()
  shift 2
  before=$(stat -c %s "$LOG" 2>/dev/null || echo 0)
  [ "${#TRACE[@]}" = 0 ] || trace=("${TRACE[@]}" -o "$WORK/$name.trace")
  start=$SECONDS
  (cd / && timeout -k 5 "$limit" "${trace[@]}" env -i PATH="$SUDO_PATH" HOME=/root \
    LOGNAME=root USER=root SHELL=/bin/bash LANG=C.UTF-8 "$DEPLOY" "$@" \
    </dev/null >"$WORK/$name.out" 2>&1)
  RC=$?
  TOOK=$((SECONDS - start))
  PID_AFTER=$(main_pid)
  touch "$WORK/$name.trace"
  if [ "$(stat -c %s "$LOG" 2>/dev/null || echo 0)" -gt "$before" ]; then
    tail -c +"$((before + 1))" "$LOG" >"$WORK/$name.log" 2>/dev/null
  else
    : >"$WORK/$name.log"
  fi
}
said() { tail -n 2 "$WORK/$1.out" | tr '\n' ' ' | cut -c1-200; }
# Successful unlink/rmdir of a path ending in "current": the name was missing for a moment.
removed_current() {
  grep -hE '(unlink|unlinkat|rmdir)\(([^"]*, )?"([^"]*/)?current/?"[,)].*= 0$' "$@" 2>/dev/null \
    | head -n 1 | sed -E 's/^[0-9]+ +//' | cut -c1-160
}

# --- the checks ----------------------------------------------------------------------------------
if [ ! -f "$DEPLOY" ] || [ ! -x "$DEPLOY" ]; then
  check "/usr/local/bin/deploy exists and can be run" 'false'
  for line in "deploy 1.1.0 exits with 0" \
    "after deploy 1.1.0, current is a symlink to releases/1.1.0" \
    "after deploy 1.1.0, hello runs release 1.1.0 and /health answers UP" \
    "deploy 1.2.0 exits with an error within 90 seconds" \
    "after deploy 1.2.0, current points back to releases/1.1.0 and 1.1.0 runs and answers" \
    "deploy 9.9.9 and deploy without a version exit with an error and change nothing" \
    "deploy replaces current in one step (never deletes it first)" \
    "deploy writes a line to /var/log/deploy.log for every attempt"; do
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
check "deploy 1.1.0 exits with 0" "[ $GOOD_RC = 0 ]"
if [ "$GOOD_RC" != 0 ]; then
  info "deploy 1.1.0 exited with $GOOD_RC after ${TOOK} s; it said: $(said good)"
fi
GOOD_LINK=0
points_to 1.1.0 && GOOD_LINK=1
check "after deploy 1.1.0, current is a symlink to releases/1.1.0" "[ $GOOD_LINK = 1 ]"
[ "$GOOD_LINK" = 1 ] || info "after deploy 1.1.0, current is $(describe_current)"
GOOD_UP=0
healthy_within 3 && GOOD_UP=1
check "after deploy 1.1.0, hello runs release 1.1.0 and /health answers UP" \
  "[ $GOOD_VERSION = 1.1.0 ] && [ $GOOD_UP = 1 ]"
if [ "$GOOD_VERSION" != 1.1.0 ]; then
  case "$GOOD_VERSION" in
    1.0.0) info "hello still ran the 1.0.0 program when deploy returned: a running program doesn't notice the switch until it is restarted" ;;
    none) info "hello.service wasn't running when deploy 1.1.0 returned" ;;
    *) info "hello ran release $GOOD_VERSION when deploy 1.1.0 returned" ;;
  esac
elif [ "$GOOD_UP" = 0 ]; then
  info "release 1.1.0 runs, but http://127.0.0.1:8080/health doesn't answer"
fi

# 2. A broken release, starting from 1.1.0.
if ! points_to 1.1.0 || [ "$(running)" != 1.1.0 ] || ! healthy; then
  start_release 1.1.0 || info "devlab could not start release 1.1.0 before deploy 1.2.0 (hello.service is $(systemctl is-active hello.service))"
fi
run_deploy bad 90 1.2.0
BAD_RC=$RC
BAD_TOOK=$TOOK
BAD_VERSION=$(settled_version "$PID_AFTER")
check "deploy 1.2.0 exits with an error within 90 seconds" \
  "[ $BAD_RC != 0 ] && [ $BAD_RC != 124 ] && [ $BAD_RC != 137 ] && [ $BAD_TOOK -lt 90 ]"
if [ "$BAD_RC" = 0 ] && [ -n "$CHANGED" ]; then
  info "deploy 1.2.0 exited with 0 after $BAD_TOOK s: the release 1.2.0 was changed (see the last line)"
elif [ "$BAD_RC" = 0 ] && points_to 1.1.0; then
  info "deploy 1.2.0 exited with 0 after $BAD_TOOK s, but current still points to 1.1.0: the switch didn't happen (mv without -T moves the new link into the folder current points to)"
elif [ "$BAD_RC" = 0 ]; then
  info "deploy 1.2.0 exited with 0 after $BAD_TOOK s, but 1.2.0 never answers /health (it crashes 2 s after it starts: journalctl -u hello)"
elif [ "$BAD_RC" = 124 ] || [ "$BAD_RC" = 137 ] || [ "$BAD_TOOK" -ge 90 ]; then
  info "deploy 1.2.0 was still running after 90 s and was stopped; wait for /health at most 30 s"
fi
BAD_LINK=0
holds 1.1.0 && BAD_LINK=1
BAD_UP=0
healthy_within 3 && BAD_UP=1
check "after deploy 1.2.0, current points back to releases/1.1.0 and 1.1.0 runs and answers" \
  "[ $BAD_LINK = 1 ] && [ $BAD_VERSION = 1.1.0 ] && [ $BAD_UP = 1 ]"
if [ "$BAD_LINK" = 0 ]; then
  info "after deploy 1.2.0, current is $(describe_current)"
elif [ "$BAD_VERSION" != 1.1.0 ]; then
  info "current points to 1.1.0 again, but when deploy returned hello ran $BAD_VERSION, not the 1.1.0 program (restart after switching back)"
elif [ "$BAD_UP" = 0 ]; then
  info "1.1.0 runs again, but /health doesn't answer"
fi

# 3. Unknown versions: nothing may change, not even a restart. From a healthy 1.1.0 again: a
# crash-looping 1.2.0 (no rollback above) gets a new main PID from systemd every few seconds.
if ! points_to 1.1.0 || [ "$(running)" != 1.1.0 ] || ! healthy; then
  start_release 1.1.0 || info "devlab could not start release 1.1.0 before deploy 9.9.9 (hello.service is $(systemctl is-active hello.service))"
fi
before_link=$(describe_current)
before_pid=$(main_pid)
run_deploy unknown 30 9.9.9
UNKNOWN_RC=$RC
unknown_link=$(describe_current)
unknown_pid=$(main_pid)
run_deploy noarg 30
NOARG_RC=$RC
noarg_link=$(describe_current)
noarg_pid=$(main_pid)
UNCHANGED=1
for v in "$UNKNOWN_RC" "$NOARG_RC"; do
  if [ "$v" = 0 ] || [ "$v" = 124 ] || [ "$v" = 137 ]; then UNCHANGED=0; fi
done
if [ "$unknown_link" != "$before_link" ] || [ "$noarg_link" != "$before_link" ] \
  || [ "$unknown_pid" != "$before_pid" ] || [ "$noarg_pid" != "$before_pid" ]; then
  UNCHANGED=0
fi
check "deploy 9.9.9 and deploy without a version exit with an error and change nothing" \
  "[ $UNCHANGED = 1 ]"
[ "$UNKNOWN_RC" != 0 ] || info "deploy 9.9.9 exited with 0"
[ "$NOARG_RC" != 0 ] || info "deploy (no version) exited with 0"
for v in "$UNKNOWN_RC" "$NOARG_RC"; do
  if [ "$v" = 124 ] || [ "$v" = 137 ]; then
    info "a deploy that should have been refused was still running after 30 s and was stopped"
    break
  fi
done
[ "$unknown_link" = "$before_link" ] || info "after deploy 9.9.9, current is $unknown_link (was $before_link)"
[ "$noarg_link" = "$unknown_link" ] || info "after deploy without a version, current is $noarg_link (was $unknown_link)"
if [ "$unknown_pid" != "$before_pid" ] || [ "$noarg_pid" != "$unknown_pid" ]; then
  info "hello.service was restarted (or stopped) by a deploy that should have been refused"
fi

# 4. How current was replaced (seen by strace in steps 1 and 2).
if [ "${#TRACE[@]}" = 0 ]; then
  check "deploy replaces current in one step (never deletes it first) (not checked: strace is missing on web1; click Reset)" 'false'
else
  REMOVED=$(removed_current "$WORK/good.trace" "$WORK/bad.trace")
  ATOMIC=1
  [ -z "$REMOVED" ] || ATOMIC=0
  check "deploy replaces current in one step (never deletes it first)" "[ $ATOMIC = 1 ]"
  [ -z "$REMOVED" ] || info "deploy deleted current before making the new one, so for a moment there was none: $REMOVED"
fi

# 5. The log: each attempt adds at least one line that names the version.
MISSING=""
for pair in good:1.1.0 bad:1.2.0 unknown:9.9.9; do
  grep -qF "${pair#*:}" "$WORK/${pair%%:*}.log" || MISSING="$MISSING ${pair#*:}"
done
LOGGED=1
[ -z "$MISSING" ] || LOGGED=0
check "deploy writes a line to /var/log/deploy.log for every attempt" "[ $LOGGED = 1 ]"
[ -z "$MISSING" ] || info "no new line in /var/log/deploy.log that names:$MISSING"
ADDED=$(cat "$WORK"/good.log "$WORK"/bad.log "$WORK"/unknown.log "$WORK"/noarg.log 2>/dev/null | wc -l)
info "the check's deploy runs added $ADDED line(s) to /var/log/deploy.log (they stay there: tail /var/log/deploy.log)"

if [ -n "$CHANGED" ]; then
  info "files in /opt/hello/releases changed since the lab started: $CHANGED(the check expects them as they were; Reset puts them back)"
fi
finish
