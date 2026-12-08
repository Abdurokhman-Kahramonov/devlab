#!/usr/bin/env bash
# devlab PostgreSQL helpers, installed at /opt/devlab/lib/postgres.sh (labs 2.7, 2.8, 2.12).
# Setup and check scripts: `source /opt/devlab/lib/postgres.sh`, then
#   devlab_pg_install              install PostgreSQL (Ubuntu's package, from the apt cache: D21)
#                                  and wait until the server answers. It installs only when there
#                                  is no cluster; if the packages are there but the cluster was
#                                  removed, it doesn't create one: devlab_pg_purge first.
#   devlab_pg_wait [seconds]       wait until the server answers (default 60 s)
#   devlab_pg_sql [-d DB] SQL      run SQL as the postgres superuser over the local socket and
#                                  print the result unaligned, without headers ("a|b" per row).
#                                  The SQL text is run as it is: pass only SQL the script wrote
#                                  itself, never text from the learner's files or tables.
#                                  A statement waits at most 5 s for a lock and runs at most 30 s
#                                  (a learner's open transaction can't hang a check); set
#                                  PGOPTIONS to change that.
#   devlab_pg_purge                remove PostgreSQL with its configuration and data
# All of them run as root.

# shellcheck source=/dev/null
source "$(dirname "${BASH_SOURCE[0]}")/apt.sh"

devlab_pg_install() {
  if ! command -v pg_lsclusters >/dev/null || [ -z "$(pg_lsclusters -h 2>/dev/null)" ]; then
    echo "Installing PostgreSQL..."
    devlab_apt_install postgresql
  fi
  systemctl enable --now postgresql >/dev/null 2>&1 || true
  devlab_pg_wait 60
}

devlab_pg_wait() {
  local secs=${1:-60}
  local end=$((SECONDS + secs))
  # Each attempt gives up after 5 s (a server that accepts connections but doesn't answer).
  while [ "$SECONDS" -lt "$end" ]; do
    if (cd / && PGCONNECT_TIMEOUT=5 runuser -u postgres -- psql -X -q -t -A -c 'select 1') \
      >/dev/null 2>&1; then
      return 0
    fi
    sleep 1
  done
  echo "PostgreSQL did not answer within $secs s." >&2
  pg_lsclusters >&2 || true
  return 1
}

devlab_pg_sql() {
  local db=postgres
  if [ "${1:-}" = -d ]; then
    db=$2
    shift 2
  fi
  # -X: no ~/.psqlrc; -v ON_ERROR_STOP=1: a failing statement gives a non-zero exit code. cd /
  # because postgres can't read root's current folder (psql would print a warning). runuser keeps
  # the environment, so PGOPTIONS reaches psql. A statement that runs into a timeout fails with
  # "canceling statement due to lock timeout" (or "statement timeout").
  (cd / && PGOPTIONS=${PGOPTIONS:--c lock_timeout=5s -c statement_timeout=30s} \
    runuser -u postgres -- psql -X -q -t -A -v ON_ERROR_STOP=1 -d "$db" -c "$1")
}

devlab_pg_purge() {
  local pkgs
  # Packages whose name starts with postgresql and that are installed or left config files: the
  # server, the client, postgresql-common. Not libpq5, which other programs use.
  # shellcheck disable=SC2016
  pkgs=$(dpkg-query -W -f '${Package} ${db:Status-Abbrev}\n' 2>/dev/null |
    awk '$1 ~ /^postgresql/ && substr($2, 2, 1) != "n" {print $1}')
  if [ -n "$pkgs" ]; then
    echo "Removing PostgreSQL left from an earlier attempt..."
    systemctl stop postgresql >/dev/null 2>&1 || true
    # shellcheck disable=SC2086
    DEBIAN_FRONTEND=noninteractive apt-get purge -y -q -o DPkg::Lock::Timeout=300 $pkgs
  fi
  rm -rf /etc/postgresql /etc/postgresql-common /var/lib/postgresql /var/log/postgresql \
    /run/postgresql
}
