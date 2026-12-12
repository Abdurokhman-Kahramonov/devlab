#!/usr/bin/env bash
# Lab 3.6 (docker): django-blog (apps-v0.3.0) in ~/blog with a working but slow Dockerfile
# (`COPY . .` before `pip install`), no .dockerignore, and ~200 MB a developer's folder collects
# that the build context should not carry. Safe to run more than once: Docker goes back to its
# clean state first.
set -euo pipefail
# shellcheck source=/dev/null
source /opt/devlab/lib/docker.sh
# shellcheck source=/dev/null
source /opt/devlab/lib/apps.sh

HOME_DIR=/home/learner
B=$HOME_DIR/blog

devlab_docker_reset

rm -rf "$B"
devlab_fetch_django_blog "$B"
install -m 644 files/Dockerfile "$B/Dockerfile"
# 3.3's entrypoint (a /bin/sh script for the image, so not a file in files/).
cat >"$B/docker-entrypoint.sh" <<'SCRIPT'
#!/bin/sh
set -e
python manage.py migrate --noinput
exec gunicorn blogsite.wsgi --bind 0.0.0.0:8000
SCRIPT
chmod 755 "$B/docker-entrypoint.sh"

# Random bytes: they don't compress, like real wheels, media and git packs.
junk() { # junk <file> <MB>
  install -d -m 755 "$(dirname "$1")"
  head -c "$(($2 * 1000000))" /dev/urandom >"$1"
}
junk "$B/.venv/lib/python3.13/site-packages/numpy/core/_multiarray.so" 60
junk "$B/.venv/lib/python3.13/site-packages/pandas/_libs/lib.so" 30
printf 'home = /usr/bin\nversion = 3.13\n' >"$B/.venv/pyvenv.cfg"
junk "$B/media-archive/2025-uploads.tar" 80
junk "$B/.git/objects/pack/pack-3f2a9c.pack" 25
printf 'ref: refs/heads/main\n' >"$B/.git/HEAD"
python3 -c 'import sqlite3, sys; c = sqlite3.connect(sys.argv[1]); c.execute("CREATE TABLE IF NOT EXISTS local_notes (note TEXT)"); c.commit()' \
  "$B/db.sqlite3"
chown -R learner:learner "$B"

echo "Lab ready: ~/blog with a slow Dockerfile, $(du -sm "$B" | cut -f1) MB in the folder."
