# The stack on a fresh server

The shop moves to a new server. The last admin left the project in `~/shopstack` with a note:
"worked fine on the old server". This server is brand new: **Docker isn't installed**. (The base
images are still on disk from the VM's preparation, so once Docker is back, nothing has to be
downloaded from Docker Hub.)

In `~/shopstack`: `compose.yaml` (services `proxy`, `shop`, `db`, `cache`), `shop/` (Dockerfile
and jar), `nginx/default.conf`, `.env.example`. The stack has **four faults**, and the database
password is written in `compose.yaml`.

## Your task
1. Install **Docker Engine from Docker's own apt repository**, as Docker's install guide for
   Ubuntu does it (https://docs.docker.com/engine/install/ubuntu/): Docker's key in
   `/etc/apt/keyrings`, checked against Docker's fingerprint
   `9DC8 5822 9FC7 DD38 854A  E2D8 8D81 803C 0EBF CD88`, and an apt source that uses **only** that
   key (`signed-by=` in a `.list` file or `Signed-By:` in a `.sources` file). Packages:
   `docker-ce docker-ce-cli containerd.io docker-buildx-plugin docker-compose-plugin`. Docker must
   start at boot.
2. Move the password into `~/shopstack/.env` (only you may read it: mode 600) and make
   `compose.yaml` refer to it.
3. Find and fix the four faults, then start the stack from `~/shopstack` with
   `docker compose up -d`.

## Done when
- `docker-ce` comes from `download.docker.com`. Ubuntu's `docker.io` package and the snap don't
  count.
- Docker's apt source names a keyring that holds Docker's key, and nothing turns off signature
  checks (`trusted=yes` / `Trusted: yes` fails).
- `docker` and `containerd` are running and enabled at boot.
- The Compose project `shopstack` (started in `~/shopstack`) runs all four services; `db` and
  `shop` are healthy; `http://<VM address>/api/products` lists the products.
- Only `proxy` publishes a port (80). Every service restarts by itself.
- `db` keeps its data in a named volume where PostgreSQL really writes it.
- The password is not in `compose.yaml`; `.env` has it as `DB_PASSWORD=…` (as in `.env.example`)
  and is mode 600.
- The check creates an order, runs `docker compose down` and `up` again, and the order is still
  there.

## Commands you'll use
`sudo apt-get`, `curl`, `gpg --show-keys`, `systemctl`, `docker compose config`, `docker compose
up -d`, `docker compose ps`, `docker compose logs`, `chmod`, `nano`.
