# Demo apps

Apps that learners deploy in the labs (project.md 11). Each builds on its own; none is part of the
devlab build.

| App | What | Build / test | Run |
|---|---|---|---|
| `shop/` | Spring Boot: products + orders, Actuator, Prometheus, chaos endpoints | `./mvnw -f apps/shop/pom.xml verify` | `java -jar shop.jar` (Java 21+) |
| `go-hello/` | Go standard library, `/` + `/health` | `go test ./...` | `PORT=8080 ./go-hello-linux-amd64` |
| `py-hello/` | Flask, `/` + `/health` | `pip install -r requirements-dev.txt && pytest` | `gunicorn -b 0.0.0.0:${PORT:-8000} app:app` |

Lab VMs download released artifacts (`shop.jar`, `go-hello-linux-*`) from the GitHub Release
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

Endpoints: `GET /`, `GET|POST /api/products`, `GET /api/products/{id}`, `GET|POST /api/orders`,
`GET /api/orders/{id}`, `/actuator/health` (`/liveness`, `/readiness`), `/actuator/prometheus`.

Chaos (only with `CHAOS_ENABLED=true`; never affects `/actuator/**` or `/chaos/**`):
`POST /chaos/slow?ms=` (0–30000), `/chaos/errors?percent=` (0–100), `/chaos/leak?mb=` (1–256 per
call, 1024 total), `/chaos/cpu?seconds=` (1–600), `/chaos/crash` (exit code 1), `/chaos/reset`;
`GET /chaos` shows the current state.
