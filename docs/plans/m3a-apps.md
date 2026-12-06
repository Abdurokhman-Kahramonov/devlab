# Plan: M3a — Demo apps + VM base

Status: **done 2026-12-07**. PR #3; release `apps-v0.1.0` published (shop.jar, go-hello
amd64/arm64, SHA256SUMS), downloaded anonymously and checksum-verified. shop smoke-tested on JDK 21.
Added during the work: `LOG_FORMAT=plain` for text logs.

## Goal
Done when:
- `apps/shop`, `apps/go-hello` and `apps/py-hello` build and pass their tests in CI.
- Tag `apps-v0.1.0` publishes `shop.jar`, `go-hello-linux-amd64`, `go-hello-linux-arm64` and
  `SHA256SUMS` as a GitHub Release, so M3b labs (1.6, 1.7) can download pinned artifacts (D4).
- The VM base (`vms/`, `vm-lib/`) and the real-VM harness (`LabCycleVmTest`, parameterized over all
  labs) are ready for M3b.

Already done in M1 (no work left): `base-cloud-init.yaml` meets §7.3, `vms/lab2.yaml` exists,
`LabCycleVmTest` runs every lab in `labs/` (one lab with `-Ddevlab.it.lab=<id>`).

Out of scope (moved to Module 3, not needed for v0.1): the GHCR image (`shop-image.yml`) and
`apps/django-blog`.

## New decisions (recorded in project.md §17)
- **D11 — shop runs with no external services by default.** `DB_URL` unset → in-memory H2;
  `REDIS_HOST` unset → in-process cache. Setting them switches to PostgreSQL / Redis with no rebuild.
  Why: Module 1 labs run only the jar on a 1–2 GB VM; later modules (Docker, K8s) set the env vars.
- **D12 — shop targets Java 21** (`maven.compiler.release=21`), built with JDK 25 like the rest.
  Why: Ubuntu 24.04 ships `openjdk-21-jre-headless` in apt, so labs install Java from the official
  Ubuntu archive (§4 "never redistribute third-party binaries") and need no extra download.

## Design

### `apps/shop` (own `pom.xml`, parent `spring-boot-starter-parent` 4.2.0, not in the root build)
- Package `dev.devlab.shop`. Dependencies (each with a one-line reason in the POM): webmvc,
  data-jpa, flyway (versioned schema; later DB labs), data-redis + cache, actuator,
  `micrometer-registry-prometheus`, `postgresql` + `h2` (runtime), validation. Tests: webmvc-test,
  testcontainers (postgresql, Redis via `GenericContainer`), `disabledWithoutDocker = true`.
- Domain: `Product(id, name, priceCents, stock)`, `Order(id, productId, quantity, totalCents,
  createdAt)`. Flyway `V1__schema.sql` (H2 + PostgreSQL compatible) and `V2__seed.sql` (5 products).
- Endpoints:
  - `GET /` (one-line text: app name, version, hostname)
  - `GET /api/products`, `GET /api/products/{id}` (cached `products`), `POST /api/products`
  - `GET /api/orders`, `GET /api/orders/{id}`, `POST /api/orders {productId, quantity}`
    (decrements stock; 400 if unknown product, quantity < 1 or not enough stock)
  - Errors as RFC 9457 problem details, no stack traces.
- Config, env only: `SERVER_PORT` (8080), `DB_URL`/`DB_USER`/`DB_PASSWORD`, `REDIS_HOST`/`REDIS_PORT`,
  `CHAOS_ENABLED` (false), `LOG_FORMAT` (`ecs` JSON; `plain` for human-readable).
- `CacheConfig`: `RedisCacheManager` (TTL 60 s) when `REDIS_HOST` is set, otherwise
  `ConcurrentMapCacheManager`. Redis health only contributes when Redis is configured.
- Actuator: expose `health`, `info`, `prometheus`. Probes enabled: `/actuator/health/liveness`,
  `/actuator/health/readiness` (readiness includes `db`).
- Chaos (`chaos` package): beans exist only with `CHAOS_ENABLED=true` (`@ConditionalOnProperty`),
  otherwise `/chaos/**` is 404. A servlet filter applies `slow` and `errors` to every request except
  `/chaos/**` and `/actuator/**` (so labs can always switch chaos off and probes keep telling the
  truth about the process).
  - `slow?ms=` 0–30000. `errors?percent=` 0–100. `leak?mb=` 1–256 per call, 1024 total.
    `cpu?seconds=` 1–600 (one busy thread per core, stops early on reset). `crash` exits with code 1
    after the response is sent (through an `Exiter` so tests don't kill the JVM). `reset` clears all.
  - Each chaos call logs a WARN line ("chaos: errors=30%"), so journalctl/Loki labs can find it.

### `apps/go-hello`
- `main.go` (standard library only): `GET /` → `Hello from go-hello on <hostname>`, `GET /health` →
  `{"status":"UP"}`. Port from `PORT` (8080). Graceful shutdown on SIGTERM. `main_test.go` uses
  `httptest`. `go.mod`: `go 1.26`.

### `apps/py-hello`
- `app.py` (Flask): same two endpoints. `requirements.txt` pins `flask==3.1.3`, `gunicorn==27.0.1`;
  `requirements-dev.txt` adds `pytest==9.2.0`. Run: `gunicorn -b 0.0.0.0:${PORT:-8000} app:app`.
  `test_app.py` uses the Flask test client.

### CI
- `build.yml` gets a job `apps`: JDK 25 → `./mvnw -B -ntp -f apps/shop/pom.xml verify` (Docker is
  available on the runner, so the Testcontainers test runs there); Go → `go vet` + `go test`;
  Python 3.12 → `pip install -r requirements-dev.txt` + `pytest`. Actions pinned by SHA.
- `apps-release.yml`, on tag `apps-v*` (and manual): builds the jar and both Go binaries
  (`CGO_ENABLED=0`, `-trimpath`), writes `SHA256SUMS`, creates the release with `gh release create`.
  `permissions: contents: write` on that job only.

## Steps
1. Plan + D11/D12 in project.md.
2. `apps/shop` with tests.
3. `go-hello`, `py-hello` with tests.
4. CI job `apps` + `apps-release.yml`.
5. After merge: tag `apps-v0.1.0`, check the release assets and checksums.

## Tests
- shop (H2, no Docker): product list/get/create, 404 for unknown id, order happy path updates
  stock and total, order validation (unknown product, quantity 0, not enough stock) → 400 problem
  JSON; `/actuator/health/liveness` and `/readiness` UP; `/actuator/prometheus` has
  `http_server_requests`; chaos off → `/chaos/slow` 404; chaos on → errors 100% gives 500 on
  `/api/products` but not on `/actuator/health`, slow adds latency, bounds rejected with 400,
  leak total cap, crash calls `Exiter`, reset clears all; `GET /` answers.
- shop (Docker): PostgreSQL + Redis containers, create order, cached product read, health includes
  `redis`.
- go-hello / py-hello: `/` and `/health` status and body; `PORT` honoured.

## Risks
- Go isn't installed on the dev machine: Go code is kept to the standard library and checked in CI.
- Docker isn't running on the dev machine: the Testcontainers test is skipped locally, runs in CI.
- JSON logs are harder to read in `journalctl` for beginners: labs may set `LOG_FORMAT=plain`.
