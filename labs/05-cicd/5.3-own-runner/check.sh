#!/usr/bin/env bash
# Lab 5.3 check. Commands are single-quoted on purpose (they run later, in check()).
# shellcheck disable=SC2016
# shellcheck source=/dev/null
source /opt/devlab/lib/check.sh
# shellcheck source=/dev/null
source /opt/devlab/lib/hello-repo.sh
devlab_hello_check_trap

# The program behind runner.service, if it is one.
runner_pid() {
  local pid
  pid=$(systemctl show -p MainPID --value runner.service)
  [ "${pid:-0}" != 0 ] && [ "$(cat "/proc/$pid/comm")" = gitea-runner ] && printf '%s\n' "$pid"
}
# Online runners that take jobs for ubuntu-latest, wherever they are registered.
runners_online() {
  devlab_gitea_api GET /admin/actions/runners | jq -e '[.runners[]
    | select(.status == "online" and any(.labels[]; .name == "ubuntu-latest"))] | length > 0'
}
export -f runner_pid runners_online devlab_gitea_api
export DEVLAB_GITEA_STATE DEVLAB_GITEA_URL

retry "runner.service is active and runs gitea-runner" 5 'systemctl is-active runner.service && runner_pid'
check "it starts at boot" 'systemctl is-enabled runner.service'
check "it runs as the user runner" 'test "$(stat -c %U "/proc/$(runner_pid)")" = runner'
check "the user runner is a system user without sudo and Docker" '
  test "$(id -u runner)" -lt 1000 || exit 1
  ! id -nG runner | tr " " "\n" | grep -qxE "sudo|docker|admin|root" &&
    ! sudo -l -U runner | grep -q "may run"'
retry "the server shows a runner online with the label ubuntu-latest" 15 'runners_online'
if ! runners_online >/dev/null 2>&1 && runner_pid >/dev/null; then
  info "The service runs, but the server has no online runner with the label ubuntu-latest. Register it with --labels ubuntu-latest:host; journalctl -u runner shows what it says."
fi

RUN=none
if runners_online >/dev/null 2>&1; then RUN=$(devlab_hello_run "$(devlab_hello_head main)" 90 push); fi
export RUN
check "the waiting run on main is finished and green" 'test "$RUN" = success'

if [ "$RUN" = success ] && PID=$(runner_pid); then
  kill -KILL "$PID"
  export PID
  retry "after a crash the service is back within 30 seconds" 30 'test "$(runner_pid)" != "$PID" && runner_pid'
  devlab_hello_clone
  echo "A line from the check." >>"$DEVLAB_CHECK_DIR/hello/README.md"
  AGAIN=none
  if runner_pid >/dev/null; then
    read -r _ SHA <<<"$(devlab_hello_propose runner)"
    AGAIN=$(devlab_hello_run "${SHA:-none}" 90 pull_request)
  fi
  export AGAIN
  check "and it does a new job" 'test "$AGAIN" = success'
else
  check "after a crash the service is back within 30 seconds (needs the lines above first)" 'false'
  check "and it does a new job (needs the lines above first)" 'false'
fi
finish
