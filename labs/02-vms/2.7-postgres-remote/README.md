# A PostgreSQL server for the shop

Until now the shop kept its data in a small database inside the app, and every restart wiped it.
The team rented a second server, `db`, for a real database. The shop on `web1` is already set up to
use it, but nobody has installed the database yet, so the shop fails at every start.

This lab has two machines, `db` and `web1`, each with its own terminal tab.

- On `web1`, `shop.service` reads its database settings from `/etc/shop/shop.env`:
  `DB_URL=jdbc:postgresql://db:5432/shop`, `DB_USER=shop`, `DB_PASSWORD=kettle-orbit-73`.
  Keep that file as it is. After 5 failed starts (about 3 minutes), systemd gives up on the shop
  (`StartLimitBurst` in its unit), so it won't come back by itself.
- `db` has nothing installed yet. `psql` (the PostgreSQL client) is installed on `web1`.

When the shop starts with a working database, it creates its own tables there and fills in its
products (with **Flyway**, a tool that runs an app's database changes in order and remembers which
ones ran).

## Your task
1. On **db**, install **PostgreSQL** and keep it running as a service that starts at boot.
2. Create the role `shop` (a **role** is PostgreSQL's word for a user) that can log in with the
   password from `shop.env`, and a database `shop` that belongs to it.
3. Make PostgreSQL listen on db's network address, not only on `localhost`.
4. In `pg_hba.conf` (the file that says who may connect from where, and how they prove who they
   are), let only `web1` log in to `shop` as `shop` over the network, with a password checked by
   `scram-sha-256`. No `trust` rules for network connections, and nothing open to every address
   or to a whole network: web1's own address (`/32`) or its name.
5. Get the shop on **web1** running on the new database.

## Done when
On **db**:
- PostgreSQL is enabled (starts at boot) and running.
- It listens on db's network address, port 5432.
- The role `shop` can log in and has a password, stored as SCRAM-SHA-256 (PostgreSQL's default).
- The database `shop` exists and belongs to `shop`.
- `pg_hba.conf` has no `trust` rule for network connections (`host` lines).
- Only web1 can log in as `shop` over the network: no rule for every address (`0.0.0.0/0`, `::/0`,
  `all`, `samenet`) or for a whole network (a mask other than `/32`), and a login from db's own
  network address is refused, with and without SSL. (The check tries both.)
- The shop's tables are in the database `shop`: Flyway ran and `products` has the shop's products.

On **web1**:
- `psql -h db -U shop shop` logs in with the password from `shop.env`; db checks it with
  SCRAM-SHA-256, and a wrong password is refused.
- The shop is ready: `curl localhost:8080/actuator/health/readiness` says `UP` (this includes its
  database). The check waits up to 120 seconds while the shop is starting.
- The shop's database connections go to PostgreSQL on db, port 5432.
- `curl localhost:8080/api/products` lists the shop's products.

devlab writes the lab machines' names and addresses into `/etc/hosts` at every Start, so `web1`
finds `db` by name. If your computer restarts and the machines get new addresses, an address you
wrote into `pg_hba.conf` is out of date: change it and reload PostgreSQL, or click **Reset**. The
same goes for `listen_addresses`: if it names db's address instead of `'*'`, PostgreSQL can't start
at all once that address is gone.

## Commands you'll use
`sudo apt install postgresql`, `pg_lsclusters`, `sudo -u postgres psql`, `\du`, `\l`, `CREATE ROLE`,
`CREATE DATABASE`, `SHOW`, `sudo nano`, `sudo systemctl restart postgresql`,
`sudo systemctl reload postgresql`, `sudo ss -ltnp`, `psql -h db -U shop shop`, `getent hosts`,
`systemctl status shop`, `journalctl -u shop`, `sudo systemctl restart shop`, `curl`.
