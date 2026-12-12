# A whole stack with Docker Compose

The shop runs in production behind nginx, with PostgreSQL for its data and Redis as a cache. The
team wants the same four pieces on one Docker host, started with **one** command, in a file they
can keep in Git. Everything is prepared in `~/stack`:

- `shop/`: the shop's `Dockerfile` (3.2's answer) and `shop.jar`;
- `nginx/default.conf`: the reverse proxy config, but `proxy_pass` still points at `CHANGE-ME`;
- `.env`: `DB_PASSWORD=…`, the password the database must use. It stays in this file.

The shop reads `DB_URL`, `DB_USER`, `DB_PASSWORD` (PostgreSQL) and `REDIS_HOST` (Redis) from its
environment, creates its tables at start and answers `/actuator/health`.

## Your task
Write `~/stack/compose.yaml` with four services:

| Service | Image | What it needs |
|---|---|---|
| `proxy` | `nginx:1.30-alpine` | the only published port: **80**; your fixed `nginx/default.conf` as `/etc/nginx/conf.d/default.conf` |
| `shop` | built from `./shop` | `DB_URL=jdbc:postgresql://db:5432/shop`, `DB_USER=shop`, `DB_PASSWORD` from `.env`, `REDIS_HOST=cache`; a **healthcheck**; starts only when `db` is **healthy** |
| `db` | `postgres:17-alpine` | database `shop`, user `shop`, password from `.env`; its data in a named volume **`dbdata`** at `/var/lib/postgresql/data`; a **healthcheck** |
| `cache` | `redis:8-alpine` | nothing special |

Every service has `restart: unless-stopped`. Then fix `proxy_pass` so nginx finds the shop, and
start everything from `~/stack` with `docker compose up -d`.

## Done when
- The four containers belong to the Compose project `stack`, started in `~/stack` (containers
  started by hand with `docker run` don't count), and all four are running.
- `db` and `shop` are `healthy`, and `shop` waits for `db` with `condition: service_healthy`.
- Every service has the restart policy `unless-stopped` (`always` also passes).
- Only `proxy` publishes a port: 80 on every VM address. 5432, 6379 and 8080 are not published.
- `http://<VM address>/api/products` lists the products (through nginx).
- PostgreSQL is really used: the `products` table is in `db`, and `db` sees a connection from the
  shop's container. Redis is really used: after a few requests for single products
  (`/api/products/1`), `cache` holds `products::…` keys.
- `db` keeps its data in the named volume `dbdata` (`stack_dbdata`, see `docker volume ls`).
- The password from `.env` is not written anywhere in `compose.yaml`.

## Commands you'll use
`nano`, `docker compose config`, `docker compose up -d`, `docker compose ps`,
`docker compose logs -f shop`, `docker compose down`, `docker exec`, `docker volume ls`, `curl`.
