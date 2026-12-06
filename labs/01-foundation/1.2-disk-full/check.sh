#!/usr/bin/env bash
# Lab 1.2 check. Commands are single-quoted on purpose (they run later, in check()).
# shellcheck disable=SC2016
# shellcheck source=/dev/null
source /opt/devlab/lib/check.sh

SECRET=/var/lib/devlab/1.2-disk-full
BACKUP=$(cat "$SECRET/backup-path" 2>/dev/null)
export SECRET BACKUP

check "/data is still mounted" 'mountpoint -q /data'
check "/data is less than 60% full" \
  'test "$(df --output=pcent /data | tail -n 1 | tr -dc "0-9")" -lt 60'
check "the file that filled the disk is gone" 'test -n "$BACKUP" && test ! -e "$BACKUP"'
check "app.log is still there, unchanged" 'sha256sum --quiet -c "$SECRET/app-log.sha256"'
check "every customer upload is still there, unchanged" \
  'cd /data/uploads && sha256sum --quiet -c "$SECRET/uploads.sha256"'
info "Now used: $(df -h --output=used,size,pcent /data 2>/dev/null | tail -n 1 | xargs)"
finish
