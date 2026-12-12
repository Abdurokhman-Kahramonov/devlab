#!/usr/bin/env bash
# Lab 3.6: requirements before code, a .dockerignore, then build blog:fast.
set -euo pipefail
cd /home/learner/blog

cat >Dockerfile <<'DOCKERFILE'
FROM python:3.13-slim
ENV PYTHONDONTWRITEBYTECODE=1 PYTHONUNBUFFERED=1 DATA_DIR=/data
WORKDIR /app
# Dependencies first: this layer is rebuilt only when requirements.txt changes.
COPY requirements.txt .
RUN pip install --no-cache-dir --require-hashes -r requirements.txt
RUN useradd --system --no-create-home blog && mkdir /data && chown blog /data
# The code last: a change here rebuilds only this layer.
COPY . .
USER blog
EXPOSE 8000
ENTRYPOINT ["/app/docker-entrypoint.sh"]
DOCKERFILE

cat >.dockerignore <<'IGNORE'
.venv/
media-archive/
.git/
db.sqlite3
.env
__pycache__/
*.pyc
Dockerfile
.dockerignore
IGNORE
chown learner:learner Dockerfile .dockerignore

docker build -t blog:fast .
