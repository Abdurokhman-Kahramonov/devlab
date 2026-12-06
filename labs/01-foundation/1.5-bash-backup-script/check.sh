#!/usr/bin/env bash
# Lab 1.5 check: runs the learner's script as learner. Commands are single-quoted on purpose
# (they run later, in check()); "~" in messages is display text.
# shellcheck disable=SC2016,SC2088
# shellcheck source=/dev/null
source /opt/devlab/lib/check.sh

export S=/home/learner/backup.sh
# The learner's script runs as learner only, never as root, with no stdin and a time limit, so a
# script that waits for input or loops forever fails its item instead of hanging the check.
as_learner() { (cd /home/learner && timeout 15 sudo -H -u learner "$@" </dev/null); }
export -f as_learner

# One real run, shared by the checks below.
T=$(sudo -u learner mktemp -d)
OUT=$(as_learner "$S" /home/learner/data "$T/backups" 2>/dev/null)
RC=$?
export T OUT RC

check "~/backup.sh exists and is executable" 'test -x "$S"'
check "it starts with a shebang line (#!)" 'test "$(head -c 2 "$S")" = "#!"'
check "no arguments: exit code 1"   'test -x "$S" || exit 1; as_learner "$S" >/dev/null 2>&1; test $? -eq 1'
check "one argument: exit code 1"   'test -x "$S" || exit 1; as_learner "$S" /home/learner/data >/dev/null 2>&1; test $? -eq 1'
check "usage message goes to stderr, not stdout" \
  'test -x "$S" && test -z "$(as_learner "$S" 2>/dev/null)" && test -n "$(as_learner "$S" 2>&1 >/dev/null)"'
check "source is not a directory: exit code 2" \
  'test -x "$S" || exit 1; as_learner "$S" /no/such/dir "$T/x" >/dev/null 2>&1; test $? -eq 2'
check "a good run exits with 0" 'test "$RC" -eq 0'
check "it creates the destination folder" 'test -d "$T/backups"'
check "it prints the full path of the archive" 'test "${OUT:0:1}" = / && test -f "$OUT"'
check "the archive is DEST_DIR/backup-YYYYmmdd-HHMMSS.tar.gz" \
  '[[ "$OUT" =~ ^$T/backups/backup-[0-9]{8}-[0-9]{6}\.tar\.gz$ ]]'
check "the archive holds the source files" \
  'test -f "$OUT" && list=$(as_learner tar -tzf "$OUT") && grep -q "notes.txt$" <<<"$list" && grep -q "config/app.conf$" <<<"$list"'
rm -rf "$T"
finish
