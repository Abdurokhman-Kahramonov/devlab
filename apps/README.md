# Demo apps

Apps that learners deploy in the labs (project.md 11). Each builds on its own; none is part of the
devlab build.

| App | What | Build / test | Run |
|---|---|---|---|
| `shop/` | Spring Boot: products + orders, Actuator, Prometheus, chaos endpoints | `./mvnw -f apps/shop/pom.xml verify` | `java -jar shop.jar` (Java 21+) |
| `go-hello/` | Go standard library, `/` + `/health` | `go test ./...` | `PORT=8080 ./go-hello-linux-amd64` (`APP_VERSION=1.1` shows the version in `/`) |
| `py-hello/` | Flask, `/` + `/health` | `pip install -r requirements-dev.txt && pytest` | `gunicorn -b 0.0.0.0:${PORT:-8000} app:app` |
| `django-blog/` | Django 5.2 LTS, posts + admin + `/health`, SQLite in `DATA_DIR` ([README](django-blog/README.md)) | `SECRET_KEY=test python manage.py test` | `manage.py migrate`, then `gunicorn blogsite.wsgi -b 0.0.0.0:8000` |

Lab VMs download released artifacts (`shop.jar`, `go-hello-linux-*`, and the source tarballs
`py-hello.tar.gz`, `django-blog.tar.gz`, `shop-src.tar.gz`) from the GitHub Release
`apps-v<version>` and check them against its `SHA256SUMS` (decision D4). Pushing a tag
`apps-v*` runs `.github/workflows/apps-release.yml`.

## shop configuration (environment variables only)

| Variable | Default | Meaning |
|---|---|---|
| `SERVER_PORT` | `8080` | HTTP port |
| `DB_URL`, `DB_USER`, `DB_PASSWORD` | in-memory H2 | PostgreSQL connection, e.g. `jdbc:postgresql://db1:5432/shop` |
| `REDIS_HOST`, `REDIS_PORT` | in-process cache | Redis for the product cache |
| `CHAOS_ENABLED` | `false` | `true` enables the chaos endpoints |
| `LOG_FORMAT` | `ecs` | JSON log format (`ecs`, `logstash`, `gelf`) or `plain` text |
| `LOG_REQUESTS` | `false` | `true` logs one line per request with method, path, status, duration and a request id (taken from `X-Request-Id` or made; the id is a JSON field, `plain` leaves it out). From `apps-v0.6.0` |

Endpoints: `GET /`, `GET|POST /api/products`, `GET /api/products/{id}`, `GET|POST /api/orders`,
`GET /api/orders/{id}`, `/actuator/health` (`/liveness`, `/readiness`), `/actuator/prometheus`.

Chaos (only with `CHAOS_ENABLED=true`; never affects `/actuator/**` or `/chaos/**`):
`POST /chaos/slow?ms=` (0–30000), `/chaos/errors?percent=` (0–100), `/chaos/leak?mb=` (1–256 per
call, 1024 total), `/chaos/cpu?seconds=` (1–600), `/chaos/crash` (exit code 1), `/chaos/reset`;
`GET /chaos` shows the current state.
