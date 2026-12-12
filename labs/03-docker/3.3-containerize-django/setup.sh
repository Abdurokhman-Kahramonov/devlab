#!/usr/bin/env bash
# Lab 3.3 (docker): the django-blog source (apps-v0.3.0, D29) in ~/blog, as a developer left it:
# a .env with the SECRET_KEY and a local db.sqlite3 lying next to the code. No Dockerfile.
# Safe to run more than once: Docker goes back to its clean state first.
set -euo pipefail
# shellcheck source=/dev/null
source /opt/devlab/lib/docker.sh
# shellcheck source=/dev/null
source /opt/devlab/lib/apps.sh

HOME_DIR=/home/learner

devlab_docker_reset

rm -rf "$HOME_DIR/blog"
devlab_fetch_django_blog "$HOME_DIR/blog"
# `head` closes the pipe early (SIGPIPE for `tr`); `|| true` keeps pipefail out of it.
secret=$(tr -dc 'A-Za-z0-9' </dev/urandom | head -c 50 || true)
printf 'SECRET_KEY=%s\n' "$secret" >"$HOME_DIR/blog/.env"
# A developer's local database: it must not end up in the image.
python3 -c 'import sqlite3, sys; c = sqlite3.connect(sys.argv[1]); c.execute("CREATE TABLE IF NOT EXISTS local_notes (note TEXT)"); c.commit()' \
  "$HOME_DIR/blog/db.sqlite3"
chown -R learner:learner "$HOME_DIR/blog"
chmod 600 "$HOME_DIR/blog/.env"

echo "Lab ready: django-blog in ~/blog ($(find "$HOME_DIR/blog" -name '*.py' | wc -l) Python files), .env and db.sqlite3 next to it."
