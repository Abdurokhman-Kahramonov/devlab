#!/usr/bin/env bash
# Lab 3.4: compose.yaml and the fixed nginx config, then `docker compose up` in ~/stack.
set -euo pipefail
cd /home/learner/stack

sed -i 's|proxy_pass http://CHANGE-ME:8080;|proxy_pass http://shop:8080;|' nginx/default.conf

cat >compose.yaml <<'YAML'
services:
  proxy:
    image: nginx:1.30-alpine
    ports:
      - "80:80"
    volumes:
      - ./nginx/default.conf:/etc/nginx/conf.d/default.conf:ro
    depends_on:
      shop:
        condition: service_healthy
    restart: unless-stopped

  shop:
    build: ./shop
    environment:
      DB_URL: jdbc:postgresql://db:5432/shop
      DB_USER: shop
      DB_PASSWORD: ${DB_PASSWORD}
      REDIS_HOST: cache
    depends_on:
      db:
        condition: service_healthy
      cache:
        condition: service_started
    healthcheck:
      test: ["CMD", "curl", "-fs", "http://localhost:8080/actuator/health"]
      interval: 5s
      timeout: 3s
      retries: 30
      start_period: 30s
    restart: unless-stopped

  db:
    image: postgres:17-alpine
    environment:
      POSTGRES_DB: shop
      POSTGRES_USER: shop
      POSTGRES_PASSWORD: ${DB_PASSWORD}
    volumes:
      - dbdata:/var/lib/postgresql/data
    healthcheck:
      test: ["CMD-SHELL", "pg_isready -U shop -d shop"]
      interval: 5s
      timeout: 3s
      retries: 20
    restart: unless-stopped

  cache:
    image: redis:8-alpine
    restart: unless-stopped

volumes:
  dbdata:
YAML
chown learner:learner compose.yaml

docker compose up -d --wait --wait-timeout 300
