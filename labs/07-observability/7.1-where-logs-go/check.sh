#!/usr/bin/env bash
# Lab 7.1 check. Commands are single-quoted on purpose (they run later, in check()).
# The limits are read from what runs: journald's own message and a new container.
# shellcheck disable=SC2016
# shellcheck source=/dev/null
source /opt/devlab/lib/check.sh
# shellcheck source=/dev/null
source /opt/devlab/lib/k8s.sh

export EXPECTED=/var/lib/devlab/7.1-where-logs-go/expected FILE=/home/learner/answers/reasons.txt
# answer <program>: the learner's value, without spaces and quotes.
answer() { tr -d " \t\r\"'" <"$FILE" | sed -n "s/^$1=//p" | tail -n 1; }
export -f answer
if [ ! -f "$FILE" ]; then info "There is no ~/answers/reasons.txt yet (three lines like stock-sync=…)."; fi
for program in stock-sync price-feed mailer; do
  export program
  check "the reason why $program had a bad night" \
    'a=$(answer "$program") && test -n "$a" && grep -qixF "$program=$a" "$EXPECTED"'
done

# journald says at every start how much it may use: this message has the numbers as fields.
USE=$(journalctl -o json MESSAGE_ID=ec387f577b844b8fa948f33cad9a75e6 _SYSTEMD_UNIT=systemd-journald.service 2>/dev/null |
  jq -r 'select((.JOURNAL_PATH // "") | startswith("/var/log/journal")) | .MAX_USE' | tail -n 1)
# Whether a limit is in the configuration at all, not only in the running journald.
SET=$(systemd-analyze cat-config systemd/journald.conf 2>/dev/null | sed -n 's/^[[:space:]]*SystemMaxUse[[:space:]]*=[[:space:]]*//p' | tail -n 1)
export USE SET
check "the journal's limit is in its configuration (SystemMaxUse)" 'test -n "$SET"'
check "the journal may use 100 to 500 MB now" \
  'test "${USE:-0}" -ge 100000000 && test "$USE" -le 524288000'
if [ -n "$SET" ] && [ "${USE:-0}" -gt 524288000 ]; then
  info "journald works with a limit of $((USE / 1048576)) MB. It reads its configuration only when it starts."
fi
check "the journal still has last night's lines of stock-sync" \
  'journalctl -u stock-sync --no-pager | grep -q "is not a number"'

check "Docker runs, and its settings file is valid for the next start" 'docker info && dockerd --validate'
# A container that is made, never started, and removed.
NEW=$(docker create --pull=never --label "$DEVLAB_CHECK_LABEL=1" alpine:3.25 true 2>/dev/null)
trap 'if [ -n "$NEW" ]; then docker rm -f "$NEW" >/dev/null 2>&1; fi' EXIT
LOG=$(docker inspect -f '{{json .HostConfig.LogConfig}}' "$NEW" 2>/dev/null)
export LOG
# limited: the most a container of this kind keeps. "local" has limits of its own: 5 files of 20 MB.
limited() {
  jq -e 'def bytes: ascii_downcase | capture("^(?<n>[0-9]+)(?<u>[kmg]?)b?$")
      | (.n | tonumber) * ({"": 1, k: 1024, m: 1048576, g: 1073741824}[.u]);
    .Type as $type | (.Config // {}) as $c
    | (if $type == "local" then {size: "20m", files: "5"} elif $type == "json-file" then {size: null, files: "1"} else {} end) as $default
    | (($c["max-size"] // $default.size) | bytes) * (($c["max-file"] // $default.files) | tonumber) <= 52428800' <<<"$LOG"
}
export -f limited
check "a new container keeps at most 50 MB of logs" 'limited'
if ! PROBLEM=$(dockerd --validate 2>&1 >/dev/null); then
  info "dockerd --validate says: $(tail -n 1 <<<"$PROBLEM" | tr -d '[:cntrl:]' | cut -c1-200)"
elif ! limited &>/dev/null && [ -n "$LOG" ]; then
  info "A new container gets: $LOG. Docker reads /etc/docker/daemon.json only when it starts."
fi
retry "the cluster runs" 60 'test "$(kubectl get nodes --no-headers | grep -cw Ready)" = 3'
finish
