#!/usr/bin/env bash
# Lab 2.7 (db): an empty server. PostgreSQL is not installed (its packages are in the apt cache,
# D21). Safe to run more than once: a PostgreSQL left from an earlier attempt is removed with its
# configuration and data.
set -euo pipefail
# shellcheck source=/dev/null
source /opt/devlab/lib/postgres.sh

devlab_pg_purge
echo "Lab ready on db: PostgreSQL is not installed."
