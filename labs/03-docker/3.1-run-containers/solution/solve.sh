#!/usr/bin/env bash
# Lab 3.1: the commands a learner would type (as root here; learner is in the docker group).
set -euo pipefail

docker volume create site
docker run -d --name web -p 8080:80 --restart unless-stopped --memory 128m --cpus 0.5 \
  -v site:/usr/share/nginx/html nginx:1.30-alpine
docker cp /home/learner/site/index.html web:/usr/share/nginx/html/index.html

docker logs legacy-app 2>&1 | sed -n 's/^session token: //p' >/home/learner/answers/log-token.txt
docker exec legacy-app cat /srv/secret.txt >/home/learner/answers/secret-token.txt
chown learner:learner /home/learner/answers/*.txt
docker rm -f legacy-app
