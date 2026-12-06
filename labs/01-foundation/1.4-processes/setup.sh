#!/usr/bin/env bash
# Lab 1.4: starts "cruncher" (a CPU hog, at low priority so the terminal stays usable) and
# "logkeeper" (holds /var/tmp/locked.dat open), both detached from this SSH session.
# Their PIDs go to a root-only folder for check.sh. Safe to run more than once.
#
# Each program runs under a copy of bash named after it (/usr/local/bin/cruncher), so top, ps,
# pgrep and lsof show "cruncher", not "bash". Running the scripts directly would show "bash":
# their "#!/usr/bin/env bash" line makes env start a process named bash.
set -euo pipefail

SECRET=/var/lib/devlab/1.4-processes
install -d -m 700 "$SECRET"

if ! command -v lsof >/dev/null || ! command -v fuser >/dev/null; then
  apt-get update -q -o DPkg::Lock::Timeout=300
  DEBIAN_FRONTEND=noninteractive apt-get install -y -q -o DPkg::Lock::Timeout=300 lsof psmisc
fi

pkill -x cruncher || true
pkill -x logkeeper || true
# Wait for old copies to exit, so the PIDs saved below are the new ones.
for _ in $(seq 20); do
  if ! pgrep -x cruncher >/dev/null && ! pgrep -x logkeeper >/dev/null; then
    break
  fi
  sleep 0.5
done
install -d -m 755 /usr/local/lib/devlab
for p in cruncher logkeeper; do
  install -m 755 "$(command -v bash)" "/usr/local/bin/$p"
  install -m 644 "files/$p" "/usr/local/lib/devlab/$p.sh"
done
rm -rf /home/learner/answers
install -d -o learner -g learner -m 755 /home/learner/answers
: > /var/tmp/locked.dat

setsid -f nice -n 19 /usr/local/bin/cruncher /usr/local/lib/devlab/cruncher.sh </dev/null >/dev/null 2>&1
setsid -f /usr/local/bin/logkeeper /usr/local/lib/devlab/logkeeper.sh </dev/null >/dev/null 2>&1

for _ in $(seq 20); do
  if pgrep -x cruncher >/dev/null && pgrep -x logkeeper >/dev/null; then
    break
  fi
  sleep 0.5
done
if ! pgrep -x cruncher >/dev/null || ! pgrep -x logkeeper >/dev/null; then
  echo "The lab programs did not start." >&2
  exit 1
fi
pgrep -xo cruncher > "$SECRET/cruncher.pid"
pgrep -xo logkeeper > "$SECRET/holder.pid"
echo "Lab ready: something is busy on this machine."
