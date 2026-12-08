Most apps keep their data in a database server, often on a machine of its own. In this lesson you
install **PostgreSQL**, make a practice user and database, log in with a password, and learn the two
settings that decide who can reach the server over the network: where it **listens**, and the rules
in **`pg_hba.conf`**.

This lab has two machines, `db` and `web1`, each with its own terminal tab. **Run it** types into
the tab that is open, so check which tab you're on. Start on **db**.

## Install PostgreSQL

On **db**:

```run
sudo apt install -y postgresql
```

Ubuntu's package creates a **cluster** (one PostgreSQL server with its own data folder and port)
called `16/main` and starts it. `pg_lsclusters` lists the clusters:

```run
pg_lsclusters
```

`Port 5432` is PostgreSQL's standard port, `online` means it runs. systemd runs each cluster as
`postgresql@VERSION-NAME`; the plain `postgresql` service starts and stops all of them, and it is
the one that is enabled at boot:

```run
systemctl status postgresql@16-main --no-pager
```

## psql and the postgres user

`psql` is PostgreSQL's command-line client. The package made a Linux user `postgres` and a
PostgreSQL superuser with the same name. On the machine itself, `psql` logs you in as the PostgreSQL
user with your Linux name (this is called **peer** login), so you run it as `postgres`:

```run
sudo -u postgres psql -c 'SELECT version()'
```

Without `-c`, `psql` opens an interactive session; `\q` leaves it. Commands that start with a
backslash belong to psql itself. `\du` lists the **roles** (PostgreSQL's users):

```run
sudo -u postgres psql -c '\du'
```

## A practice role and database

A role that may log in needs `LOGIN`, and a password if it logs in over the network:

```run
sudo -u postgres psql -c "CREATE ROLE practice LOGIN PASSWORD 'practice-pass'"
```

A database belongs to a role, its **owner**. `createdb -O ROLE NAME` is a shortcut for
`CREATE DATABASE NAME OWNER ROLE`:

```run
sudo -u postgres createdb -O practice practice
```

`\l` lists the databases with their owners:

```run
sudo -u postgres psql -c '\l'
```

Since PostgreSQL 15, only a database's owner (and the superuser) may create tables in it at first.
An app that creates its own tables, as the shop does, has to own its database.

```quiz
The shop creates its tables itself. Which database setup works?
- [x] The database belongs to the shop's role
- [ ] The database belongs to postgres, and the shop's role can log in to it
- [ ] Any database, as long as the role has a password
```

PostgreSQL doesn't keep the password itself, only a **SCRAM-SHA-256** verifier made from it (the
default since PostgreSQL 14). A login then proves it knows the password without sending it:

```run
sudo -u postgres psql -c "SELECT rolname, left(rolpassword, 14) AS stored_as FROM pg_authid WHERE rolname = 'practice'"
```

## Log in with a password

Peer login only works on the machine itself, through a socket file. Over TCP, even to 127.0.0.1,
you give a host (`-h`), a role (`-U`) and a database (`-d`), and PostgreSQL asks for the password.
`PGPASSWORD` hands it over without the question (handy here; on a real shell, let psql ask):

```run
PGPASSWORD=practice-pass psql -h 127.0.0.1 -U practice -d practice -c 'SELECT current_user, inet_server_addr()'
```

## Where PostgreSQL listens

```run
sudo ss -ltnp 'sport = :5432'
```

Only `127.0.0.1` (the **loopback** address; machines with IPv6 also show `[::1]`): the server
answers programs on db itself, and nobody else. The setting is `listen_addresses`, and its default
is `localhost`:

```run
sudo -u postgres psql -c 'SHOW listen_addresses'
```

It can be a list of db's addresses, or `*` for every address. The settings file is
`postgresql.conf`; on Ubuntu, files in its `conf.d/` folder are read after it (the last value read
wins), so you can put your changes in a small file of your own:

```run
sudo -u postgres psql -c 'SHOW config_file'
```

```run
ls /etc/postgresql/16/main/
```

Some settings take effect on a **reload** (`sudo systemctl reload postgresql`), others only on a
**restart**. The `context` column says which: `postmaster` means restart, `sighup` means reload
(`pg_hba.conf` itself always takes effect on a reload):

```run
sudo -u postgres psql -c "SELECT name, setting, context FROM pg_settings WHERE name IN ('listen_addresses', 'port', 'log_line_prefix')"
```

```quiz
You changed `listen_addresses` and ran `sudo systemctl reload postgresql`. What happens?
- [x] Nothing yet: it only changes on a restart
- [ ] PostgreSQL listens on the new addresses
- [ ] PostgreSQL stops
```

## pg_hba.conf: who may log in, from where, how

Listening is not enough: every new connection is matched against `pg_hba.conf` ("host-based
authentication"). Where is it?

```run
sudo -u postgres psql -c 'SHOW hba_file'
```

Its lines without the comments:

```run
sudo grep -vE '^[[:space:]]*(#|$)' /etc/postgresql/16/main/pg_hba.conf
```

Each line is `TYPE  DATABASE  USER  ADDRESS  METHOD`:

| Field | Meaning |
|---|---|
| TYPE | `local` = the socket file on this machine, `host` = TCP (over the network or to 127.0.0.1); `hostssl` / `hostnossl` = TCP only with / only without SSL (encryption) |
| DATABASE, USER | Names, or `all` |
| ADDRESS | Where the connection comes from: `10.1.2.3/32` (one machine), `10.1.2.0/24` (a network), a host name, or `0.0.0.0/0` (everywhere) |
| METHOD | `scram-sha-256` = password with SCRAM; `peer` = Linux user name; `reject` = refuse; `trust` = no password at all |

`trust` on a `host` line lets anyone who can reach the port log in as that user, without a
password. Never use it for network connections.

PostgreSQL reads the lines from the top, and the **first line that matches** the connection decides;
the lines below it don't count. The view `pg_hba_file_rules` shows the file as PostgreSQL reads it,
with line numbers and errors:

```run
sudo -u postgres psql -c 'SELECT line_number, type, database, user_name, address, auth_method FROM pg_hba_file_rules'
```

## First match wins

Add a line at the **end** that refuses `practice` from 127.0.0.1, and reload:

```run
echo 'host practice practice 127.0.0.1/32 reject' | sudo tee -a /etc/postgresql/16/main/pg_hba.conf
```

```run
sudo systemctl reload postgresql
```

```run
PGPASSWORD=practice-pass psql -h 127.0.0.1 -U practice -d practice -c 'SELECT 1'
```

Still works: the line `host all all 127.0.0.1/32 scram-sha-256` comes first and matches. Move the
rule to the top (`sed -i '1i …'` inserts a line before line 1) and reload again:

```run
sudo sed -i '/^host practice practice/d' /etc/postgresql/16/main/pg_hba.conf
```

```run
sudo sed -i '1i host practice practice 127.0.0.1/32 reject' /etc/postgresql/16/main/pg_hba.conf
```

```run
sudo systemctl reload postgresql
```

```run
PGPASSWORD=practice-pass psql -h 127.0.0.1 -U practice -d practice -c 'SELECT 1'
```

`pg_hba.conf rejects connection`: now the reject line matches first. Remove it again:

```run
sudo sed -i '/^host practice practice/d' /etc/postgresql/16/main/pg_hba.conf
```

```run
sudo systemctl reload postgresql
```

```quiz
`pg_hba.conf` has `host all all 0.0.0.0/0 scram-sha-256` on line 5 and `host shop shop 10.0.0.7/32 scram-sha-256` on line 6. Who can log in as shop over the network?
- [x] Anyone who knows the password, from any address: line 5 matches first
- [ ] Only 10.0.0.7: line 6 is more exact
- [ ] Nobody
```

## From web1

Switch to the **web1** tab. devlab wrote the lab machines into `/etc/hosts`, so web1 finds db by
name:

```run
getent hosts db
```

`pg_isready` asks a server whether it accepts connections, without logging in:

```run
pg_isready -h db
```

`no response`: db doesn't listen on its network address yet. Once it does, `psql -h db` from here
shows the next problem, if there is one:

| psql says | Meaning |
|---|---|
| `Connection refused` | Nothing listens there (`listen_addresses`) |
| `no pg_hba.conf entry for host "10.…"` | It listens, but no line allows this address, role and database |
| `password authentication failed` | A line matched; the role has no password, or a different one |

The message `no pg_hba.conf entry` also tells you the address the connection came from: that is the
address to allow. A host name in `pg_hba.conf` works too: PostgreSQL looks up the name of the
address the connection comes from and checks that the name leads back to that address. In this lab
that lookup uses db's `/etc/hosts`, which devlab updates at every Start, so a name keeps working
when the addresses change.

## The shop on web1

The shop runs as `shop.service` and reads its database settings from an **environment file**
(variables the unit loads with `EnvironmentFile=`):

```run
systemctl cat shop --no-pager
```

```run
sudo cat /etc/shop/shop.env
```

`Restart=on-failure` starts it again 30 seconds (`RestartSec=30`) after it fails, but
`StartLimitBurst=5` with `StartLimitIntervalSec=600` makes systemd give up after 5 starts in 10
minutes. The status shows what happened:

```run
systemctl status shop --no-pager
```

```run
journalctl -u shop -n 20 --no-pager
```

A service that gave up stays `failed` until you start it again. If you start it again while the
limit is still counting, systemd says `start request repeated too quickly`;
`sudo systemctl reset-failed shop` clears the count. Once the shop runs, its readiness check
includes the database:

```run
curl -s localhost:8080/actuator/health/readiness
```

## Clean up

Switch back to **db** and remove the practice database and role:

```run
sudo -u postgres dropdb practice
```

```run
sudo -u postgres psql -c 'DROP ROLE practice'
```

## You're ready

| Command | What it does |
|---|---|
| `pg_lsclusters` | Lists PostgreSQL clusters with port and status |
| `sudo -u postgres psql -c 'SQL'` | Runs SQL as the superuser (`\du` roles, `\l` databases) |
| `CREATE ROLE NAME LOGIN PASSWORD '…'` | A role that can log in with a password |
| `sudo -u postgres createdb -O OWNER NAME` | A database that belongs to `OWNER` |
| `SHOW listen_addresses` / `SHOW hba_file` | Shows a setting / where `pg_hba.conf` is |
| `pg_hba_file_rules` | `pg_hba.conf` as PostgreSQL reads it |
| `sudo systemctl reload postgresql` / `restart` | Rereads settings / restarts (needed for `listen_addresses`) |
| `psql -h HOST -U ROLE -d DB` | Logs in over TCP with a password |
| `sudo systemctl reset-failed NAME` | Lets systemd start a service that hit its start limit |

Press **Go to practice**.
