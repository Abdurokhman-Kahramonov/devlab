#!/usr/bin/env bash
# Lab 3.3: Dockerfile, .dockerignore and entrypoint a learner would write, then build and run.
set -euo pipefail
cd /home/learner/blog

cat >Dockerfile <<'DOCKERFILE'
FROM python:3.13-slim
ENV PYTHONDONTWRITEBYTECODE=1 PYTHONUNBUFFERED=1 DATA_DIR=/data
WORKDIR /app
COPY requirements.txt .
RUN pip install --no-cache-dir --require-hashes -r requirements.txt
COPY . .
RUN useradd --system --no-create-home blog && mkdir /data && chown blog /data
USER blog
EXPOSE 8000
ENTRYPOINT ["/app/docker-entrypoint.sh"]
DOCKERFILE

cat >.dockerignore <<'IGNORE'
.env
db.sqlite3
data/
__pycache__/
*.pyc
Dockerfile
.dockerignore
IGNORE

cat >docker-entrypoint.sh <<'SCRIPT'
#!/bin/sh
set -e
python manage.py migrate --noinput
exec gunicorn blogsite.wsgi --bind 0.0.0.0:8000
SCRIPT
chmod 755 docker-entrypoint.sh
chown learner:learner Dockerfile .dockerignore docker-entrypoint.sh

docker build -t blog:1.0 .
docker rm -f blog >/dev/null 2>&1 || true
docker run -d --name blog -p 8000:8000 -v blog-data:/data --env-file .env --restart unless-stopped blog:1.0
for _ in $(seq 60); do
  curl -fs localhost:8000/health >/dev/null && exit 0
  sleep 1
done
echo "blog did not become healthy" >&2
docker logs blog >&2
exit 1
