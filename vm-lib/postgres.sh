#!/usr/bin/env bash
# devlab PostgreSQL helpers, installed at /opt/devlab/lib/postgres.sh (labs 2.7, 2.8, 2.12).
# Setup and check scripts: `source /opt/devlab/lib/postgres.sh`, then
#   devlab_pg_install              install PostgreSQL (Ubuntu's package, from the apt cache: D21)
#                                  and wait until the server answers
#   devlab_pg_wait [seconds]       wait until the server answers (default 60 s)
#   devlab_pg_sql [-d DB] SQL      run SQL as the postgres superuser over the local socket and
#                                  print the result unaligned, without headers ("a|b" per row)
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
  for _ in $(seq "$secs"); do
    if runuser -u postgres -- psql -X -q -t -A -c 'select 1' >/dev/null 2>&1; then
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
  # because postgres can't read root's current folder (psql would print a warning).
  (cd / && runuser -u postgres -- psql -X -q -t -A -v ON_ERROR_STOP=1 -d "$db" -c "$1")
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
