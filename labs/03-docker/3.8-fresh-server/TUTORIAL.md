This is a boss lab: a new server without Docker, and a stack that "worked on the old server". This
lesson shows how apt decides which software to trust, so you can install Docker the safe way, and
a method for finding the faults. Docker is not installed on this VM right now, so the examples use
Ubuntu's own repository and tools you already know.

Press **Run it** to try each command in the terminal on the right.

## How apt trusts a repository

apt installs only packages whose list is **signed** by a key it trusts for that repository. Each
repository is described in a file under `/etc/apt/sources.list.d/`. Ubuntu's own uses the newer
**deb822** format, a `.sources` file with one field per line:

```run
cat /etc/apt/sources.list.d/ubuntu.sources
```

| Field | What it means |
|---|---|
| `Types: deb` | Binary packages |
| `URIs:` | Where the repository lives |
| `Suites:` | Which release (`noble` is Ubuntu 24.04) |
| `Components:` | Which parts of it |
| `Signed-By:` | The **only** key file allowed to sign this repository |

The older one-line format says the same in a `.list` file:
`deb [signed-by=/path/to/key] https://… noble stable`.

```quiz
What does `Signed-By:` in a `.sources` file do?
- [x] It names the only key that may sign that repository's package lists
- [ ] It signs the packages you install
- [ ] It names the user who added the repository
```

## Check a key before trusting it

A key file can be read without adding it anywhere: `gpg --show-keys` prints its **fingerprint**,
a long number that identifies the key. Compare it with the one the project publishes on its own
website before you use the key:

```run
gpg --show-keys /usr/share/keyrings/ubuntu-archive-keyring.gpg
```

Keys go in `/etc/apt/keyrings/` (for your own additions) and are named by `Signed-By:`; nothing
else trusts them. Old guides add keys with `apt-key` or put them in `/etc/apt/trusted.gpg.d/`:
then they are trusted for **every** repository, which is what `Signed-By` avoids.

Never "fix" a key error with `trusted=yes` (or `Trusted: yes`): it turns off the signature check,
and apt installs whatever that address serves.

```quiz
`apt-get update` complains that a repository is not signed. What is the safe fix?
- [x] Download the project's key, check its fingerprint, and name it in `signed-by` / `Signed-By:`
- [ ] Add `trusted=yes` to the source line
- [ ] Copy the key into `/etc/apt/trusted.gpg.d/` for all repositories
```

## Where did a package come from?

`apt-cache policy` shows the installed version and which repository offers it:

```run
apt-cache policy curl
```

The line with `***` is the installed version; under it are the repositories that have it, and
`/var/lib/dpkg/status` means "installed on this machine". After Docker is installed, the same
command for `docker-ce` should show `download.docker.com`.

Ubuntu also has its own packages called `docker.io`. They work, but they are not Docker's
releases and lag behind them; this task asks for Docker's.

```run
apt-cache policy docker.io
```

## Start at boot

Installing a service doesn't always mean it starts after a reboot. `systemctl is-enabled` says if
it starts at boot, `is-active` if it runs now:

```run
systemctl is-enabled cron
```

```run
systemctl is-active cron
```

`systemctl enable --now <unit>` does both at once.

## Who may use Docker?

Docker's socket belongs to the `docker` group: its members can run `docker` without `sudo`
(and so can do anything root can on this machine). The group is created when Docker is
installed; a new group membership counts only in a **new** login:

```run
id learner
```

## A method for a broken stack

1. **Follow the request**: from the visitor to `proxy`, to `shop`, to `db` and `cache`. At each
   step: does it run, what does its log say, does it reach the next one where that one really
   listens?
2. **Inside a container, `localhost` is that container.** Services reach each other by service
   name.
3. **Only what visitors need gets a port on the VM.** A database or cache with a published port is
   open to everyone who reaches the VM.
4. **Data goes where the program writes it.** A volume mounted next to the data directory keeps
   nothing: the database writes its files into the container, and they are gone when the
   container is recreated.
5. **One change at a time**, then `docker compose up -d` and look again.

Useful once Docker is back: `docker compose config`, `docker compose ps`,
`docker compose logs <service>`, `docker image inspect <image>` (its `Env` and `Volumes`), and
`ss -tlnp` to see which ports the VM listens on.

```quiz
The shop's log says `Connection to localhost:5432 refused`, and PostgreSQL runs as the Compose service `db`. What is wrong?
- [x] The shop looks for PostgreSQL in its own container; it should use the host name `db`
- [ ] PostgreSQL is not installed in the shop's image
- [ ] Port 5432 must be published on the VM
```

Now open **Practice**: the server is waiting.
