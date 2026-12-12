#!/usr/bin/env bash
# Lab 3.2: the Dockerfile and the commands a learner would use.
set -euo pipefail

cat >/home/learner/shop/Dockerfile <<'DOCKERFILE'
FROM eclipse-temurin:21-jre-noble
RUN useradd --system --no-create-home shop
WORKDIR /app
COPY shop.jar /app/shop.jar
USER shop
EXPOSE 8080
ENTRYPOINT ["java", "-jar", "/app/shop.jar"]
DOCKERFILE
chown learner:learner /home/learner/shop/Dockerfile

cd /home/learner/shop
docker build -t shop:1.0 .
docker rm -f shop >/dev/null 2>&1 || true
docker run -d --name shop -p 8080:8080 --restart unless-stopped shop:1.0
for _ in $(seq 90); do
  curl -fs localhost:8080/actuator/health >/dev/null && exit 0
  sleep 1
done
echo "shop did not become healthy" >&2
exit 1
