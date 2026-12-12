# Plan: M6 — Module 2 "Rented VMs" → v0.2

Status: **done** (2026-12-10): v0.2.0 released
(https://github.com/Abdurokhman-Kahramonov/devlab/releases/tag/v0.2.0). Approved 2026-12-07: the
owner took D19–D24 and the smaller choices as recommended; step 1 wrote them into project.md
(§7.4, §12.2, §13, §14, §17). The manual macOS run in "Done when" was replaced by CI-only
testing (D25, step 12).

## Goal
Learners practise the everyday work on a few rented servers: nginx, DNS, deploying apps as
services, backups, snapshots, PostgreSQL, deploy scripts, load balancing, hardening, and one
multi-cause incident. Twelve labs, using the VMs `lb`, `web1`, `web2` and `db`, at most three of
them running at a time. Released as **v0.2**.

**Done when:**
- every Module 2 lab (2.1–2.12) passes the real-VM cycle `start → check FAIL → solve → check PASS
  → reset → check FAIL` (`LabCycleVmTest`), locally and in `labs-e2e` CI (Module 1 stays green);
- `devlab lint` and shellcheck are green;
- every lab has `TUTORIAL.md` (6.7), `README.md`, 3 hints and `solution/`; every `run` command of
  every tutorial has been run on a real lab VM;
- v0.2.0 is published by `release.yml` (installers contain Module 2), and a 3-VM lab (2.10) and
  2.6 were done by hand on Windows (HCS) and macOS arm64.

## Design

### Course
`labs/course.yaml` gets module 2: `dir: 02-vms`, title `{ en: "Rented VMs", uz: "VM ijarasi" }`
(as in §6.1). Lab format, `VmProvider`, URLs and CLI stay unchanged.

### Labs (refined §13 table)
All labs: `profile: lite` (they all work with 1 GB VMs), setup as root and idempotent, answers in
`/var/lib/devlab/<lab>/` (mode 700). Every check that changes state (stops a service, adds a
firewall rule, runs the learner's script) undoes it in a `trap`, so Check can be clicked again.
Names served by lab DNS end in **`lab.internal`** (`.internal` is reserved for private networks,
so it never clashes with a real domain).

| ID | VMs | Diff. / min | Requires | Scenario (setup) | Learner does | Check verifies |
|---|---|---|---|---|---|---|
| 2.1-nginx-static-site | web1 | easy / 25 | 1.8 | Site sources (`index.html`, `about.html`, `404.html`, `style.css`) in `~/site-src`; nginx not installed | Install nginx; publish the site from `/var/www/acme` with its own server block as the default site; custom 404 page; disable the stock site | nginx enabled + active, `nginx -t` OK; `/` and `/about.html` equal the sources (`cmp`); `/missing` answers 404 with the custom page; the stock "Welcome to nginx" page is gone; root is `/var/www/acme` (not the home dir; no symlink or bind mount there), files not world-writable; works on web1's own address, not only localhost |
| 2.2-reverse-proxy-shop | web1 | medium / 30 | 2.1, 1.6 | shop installed as `shop.service`, listening on all interfaces :8080; nginx installed with the stock site | Proxy `:80` → shop; pass `Host`, `X-Real-IP`, `X-Forwarded-For`, `X-Forwarded-Proto`; make shop listen on 127.0.0.1 only (`SERVER_ADDRESS` in a unit drop-in); friendly maintenance page for 502/503/504 | `/api/products` via :80 returns the product JSON; :8080 answers on 127.0.0.1 but not on web1's address; `nginx -t` OK; the request nginx passes to shop (one request captured on `lo` with tcpdump) carries the visitor's `Host`, `X-Real-IP`/`X-Forwarded-For` = the client address and `X-Forwarded-Proto: http`; with shop stopped (by the check), :80 returns 502/503 with the maintenance page text, then shop is started again |
| 2.3-dns-dnsmasq | lb, web1 | medium / 35 | 1.9 | lb runs nginx with a small "lb" page; dnsmasq not installed | On lb: install dnsmasq, serve `lab.internal` from `/etc/hosts` (`domain`, `expand-hosts`, `local=`), alias `shop.lab.internal` → lb, without fighting systemd-resolved over port 53. On web1: send `~lab.internal` queries to lb (resolved drop-in) | lb: dnsmasq enabled + active; systemd-resolved still owns `127.0.0.53:53` and answers; `dig @lb web1.lab.internal` = web1's IP; `dig @lb shop.lab.internal` ends with lb's IP; an unknown `nope-N.lab.internal` is NXDOMAIN and not forwarded (tcpdump sees no question for it leave lb). web1: `getent hosts web1.lab.internal` and `shop.lab.internal` resolve to the right IPs through DNS (no `lab.internal` names in web1's `/etc/hosts`), and tcpdump sees web1 send those questions to lb; `curl http://shop.lab.internal/` shows the lb page; INFO lines for stale addresses and for a setting made only with `resolvectl` |
| 2.4-apps-behind-nginx | web1 | medium / 40 | 2.2 | go-hello binary in `/opt/go-hello`, py-hello in `/opt/py-hello` (Flask + gunicorn from apt), nginx installed (D22) | Write `go-hello.service` (127.0.0.1:9001) and `py-hello.service` (gunicorn, 127.0.0.1:9002), not as root, restart on failure; two nginx server blocks `go.lab.internal` / `py.lab.internal` | both units enabled + active, not root, listening on 127.0.0.1 only; `curl -H 'Host: go.lab.internal' localhost/` answers "go-hello", same for py; `/health` UP through nginx; any other name (`Host: other-N.lab.internal`) reaches neither app; go-hello and py-hello are each back within 15 s after `kill -9` (the trap starts one that stays down) |
| 2.5-backups-restic | web1 | medium / 35 | 1.5 | App data in `/srv/appdata`; a separate 500 MB "backup disk" at `/backup` (loop, like 1.2); an old restic repo `/backup/old-repo` (password given) whose snapshot holds `contracts/2025-annual.pdf`, which is missing on disk | `restic init` a repo at `/backup/restic` (password file `/root/.restic-password`, mode 600); write `/usr/local/bin/backup.sh` (backup `/srv/appdata`, then `forget --keep-daily 7 --keep-weekly 4 --prune`, non-zero exit on failure); cron daily 02:30; restore the lost contract from the old repo | repo valid with the password file (root, no group/other bits); cron (root's crontab, `/etc/crontab` or a `/etc/cron.d` file cron accepts) runs `backup.sh` as root at 02:30; the check runs `backup.sh` with a bare cron environment (`env -i HOME=/root LOGNAME=root SHELL=/bin/sh PATH=/usr/bin:/bin`, no stdin) in a private mount namespace, on a copy of the repo: exit 0, a new snapshot appears that contains a marker file the check just created, and restoring it gives the same bytes; the restic commands it really runs (a wrapper over the binary) include `forget --keep-daily 7 --keep-weekly 4` and a prune; a second run with the repo hidden exits non-zero; restored contract matches the signed version's SHA-256 |
| 2.6-snapshot-rollback | web1 | hard / 35 | 1.2 | A loop-backed LVM volume group `vgdata`, LV `app` mounted at `/srv/app` (app files + checksums), free space for a snapshot; `/usr/local/bin/upgrade-app` (a "migration" that ruins the data; it logs `lvs` at run time) and `app-selfcheck` (D20) | Take an LVM snapshot `before-upgrade`, run `upgrade-app`, see `app-selfcheck` fail, roll back with `lvconvert --merge` (unmount, merge, remount) | `upgrade-app` ran on `vgdata/app` itself and its log shows a snapshot of it existed at that moment; `/srv/app` data matches the original checksums and nothing the upgrade added is left; `app-selfcheck` passes; `/srv/app` is mounted from `vgdata/app`; no snapshot of `app` is left and no merge is waiting; the files are the originals (inode numbers + change times from setup), not copies |
| 2.7-postgres-remote | db, web1 | medium / 40 | 2.2 | web1: shop as `shop.service` with `/etc/shop/shop.env` (`DB_URL=jdbc:postgresql://db:5432/shop`, `DB_USER=shop`, fixed `DB_PASSWORD` shown in the README, see "Values shared across VMs"), failing at start and giving up after 5 tries (`RestartSec=30`, `StartLimitBurst=5` in 600 s); `postgresql-client`. db: nothing installed | On db: install PostgreSQL, create role `shop` (password from the env file) and database `shop` owned by it, listen on the network, `pg_hba` allows only web1 (`scram-sha-256`); restart the shop | web1 (checked first): `psql -h db -U shop shop` works, also with `require_auth=scram-sha-256`, a wrong password is refused; shop readiness UP (includes `db`) within 120 s; its connections go to db:5432; `/api/products` lists the seed data. db: service enabled + active, listens on its network address; role `shop` can log in with a SCRAM password; `shop` owns `shop`; `pg_hba_file_rules` has no `trust` host rule and no `0.0.0.0/0` / `::/0` / `all` / `samenet` rule or mask wider than `/32` for `shop`, and logins from db's own address with and without SSL get "no pg_hba.conf entry"; `products` filled by Flyway |
| 2.8-restore-dropped-table (B) | db | boss / 40 | 2.7 | PostgreSQL with the shop schema + data; `/var/backups/postgres/` has 3 nightly dumps (custom format): the newest is truncated (the job died; its list still reads), the one before is good; after that dump, 2 products were added; then `orders` was dropped | Find the newest **usable** dump (`pg_restore -f /dev/null`), restore only `orders` with its identity, sequence value and constraints (`-l`/`-L` list editing), keep today's products | `orders` exists, row count + checksum = the good dump; primary key and foreign key to `products` exist; the role `shop` can insert a new order (identity OK; rolled back, sequence put back); the 2 products added after the dump still exist; nothing else was dropped/recreated (`products` and database OIDs unchanged) |
| 2.9-deploy-rollback | web1 | hard / 45 | 1.5, 2.4 | `/opt/hello/releases/{1.0.0,1.1.0,1.2.0}`, `current` → 1.0.0, `hello.service` runs `current/app` on :8080; 1.2.0 is a broken build (keeps running, systemd says `active`, but `/health` answers 503: a failed migration) | Write `/usr/local/bin/deploy <version>`: refuse unknown versions, switch `current` atomically, restart, poll `/health` up to 30 s, roll back + exit non-zero on failure, log every attempt to `/var/log/deploy.log` | check runs it as root (sudo's `PATH` and `SUDO_*` variables, no stdin, under `strace -ff`), starting each step from a release it sets up itself: from 1.0.0, `deploy 1.1.0` → 0, `current` a symlink to 1.1.0, hello's main process runs the 1.1.0 program when deploy returns (`/proc/PID/exe`), health OK; from 1.1.0, `deploy 1.2.0` → non-zero within 90 s, `current` a symlink to 1.1.0 again, the 1.1.0 program runs when deploy returns, health OK; from 1.0.0, `deploy 1.2.0` → back to 1.0.0 the same way; `deploy 9.9.9` and `deploy` without a version → non-zero, `current` and hello's main PID unchanged; `current` never missing (no successful `unlink`/`rmdir` of it, nor a rename with it as the source, in any process's trace); a new log line naming 1.1.0, 1.2.0 (both runs), 9.9.9 |
| 2.10-load-balancer | lb, web1, web2 | hard / 40 | 2.2 | go-hello on web1 and web2 (:8080, answers with its hostname); web2's service installed but disabled; lb: nginx with the stock site | Enable web2's app; nginx upstream on lb with both servers; fail over fast: a server that **goes silent** (not just refuses) must not make users wait more than 3 s (`proxy_connect_timeout`, `max_fails`/`fail_timeout`) | web1/web2: `go-hello.service` enabled + active, answers on the VM's address :8080. lb (requests to lb's own address): `nginx -t` OK; 20 requests all answered by go-hello, by both web1 and web2; check blocks web1 on lb with `iptables … REJECT`: 10/10 answered (web2); block lifted: web1 answers again within 30 s; then `DROP`: 10/10 answered, each in < 3 s; rules removed by `trap`, which also waits until web1 is used again |
| 2.11-harden-ssh-firewall | lb, web1, web2 | medium / 40 | 1.8, 2.10 | The 2.10 setup, solved (lb balances web1 + web2; the pieces in `vm-lib/apps.sh`); on every VM a "legacy" drop-in `10-legacy.conf` turns on password login (also keyboard-interactive), root password login, X11 forwarding, `MaxAuthTries 10` (and wins, because sshd takes the first value it reads); ufw off | On all three VMs: effective sshd settings hardened (D24: root stays key-only, not off); ufw on with default deny; lb allows 22 + 80; web1/web2 allow 22, and 8080 only from lb | per VM: `sshd -T` shows `passwordauthentication no`, `permitrootlogin without-password`, `x11forwarding no`, `maxauthtries` ≤ 3, `kbdinteractiveauthentication no`; the running sshd offers a new connection only `publickey` (`ssh -o PreferredAuthentications=none`); ufw active, enabled at boot, default deny incoming. Behaviour: from lb `web1:8080` and `web2:8080` answer, their port 22 too, and a test service on 9123 (a transient unit the web checks start, `RuntimeMaxSec=180`, a new one per Check) doesn't; from web1 `web2:8080` is blocked and the other way round; from web1/web2 lb answers on 22 and 80 and `lb:80` still balances |
| 2.12-site-down-3am (B) | lb, web1, db | boss / 60 | 2.2, 2.7 | Working stack (lb nginx → shop on web1 → PostgreSQL on db), then three faults: lb has a half-done edit (syntax error) and the upstream on the wrong port; web1's unit got `MemoryMax=64M` ("cost saving"), so the JVM is OOM-killed in a loop; db's `listen_addresses` went back to `localhost` | Find and fix all three using `systemctl status`, `journalctl`, `nginx -t`, `ss`, `psql`; write a short note `~/postmortem.md` | lb: nginx active, `nginx -t` OK, `/api/products` via lb's address returns the same answer setup saved while everything worked (SHA-256); web1: shop readiness UP, same main PID and no restarts during 20 s, memory limit of its cgroup ≥ 256 MB or none; db: listens on its network address, `pg_hba` not opened to everyone (no `trust` host rule, no rule for all addresses or a wider mask, a login from db's own address is refused), data intact (product count + checksum, including 2 products setup adds after the seed, so a database made again from scratch fails); INFO line if `~/postmortem.md` on lb is missing (not a FAIL) |

Setup per VM uses the D14 list form. Examples:
- 2.10: `{on: lb, script: setup-lb.sh}`, `{on: web1, script: setup-web.sh}`, `{on: web2, script:
  setup-web.sh}` (same file on two VMs is allowed: the rule is "unique per VM").
- 2.12: `db: setup-db.sh` → `web1: setup-web1.sh` (shop starts once, Flyway creates and seeds the
  schema, then 2 more products) → `lb: setup-lb.sh` (saves the products answer through lb, then
  applies its own fault) → `web1: break-web1.sh` → `db: break-db.sh`. Setup scripts run in list
  order, so the faults are added after the stack has worked once (a VM may appear twice).

### VMs and host resources (D19)
| VM | Used by | Size | Per-VM cloud-init (D21) |
|---|---|---|---|
| `web1` | 2.1, 2.2, 2.3, 2.4, 2.5, 2.6, 2.7, 2.9, 2.10, 2.11, 2.12 | `standard` (follows Settings: 2 GB, or 1 GB on lite) | `web-cache-cloud-init.yaml` |
| `web2` | 2.10, 2.11 | `standard` | `web-cache-cloud-init.yaml` |
| `lb` | 2.3, 2.10, 2.11, 2.12 | `standard` | `lb-cache-cloud-init.yaml` |
| `db` | 2.7, 2.8, 2.12 | `standard` | `db-cache-cloud-init.yaml` |

At most **three** VMs run at once (design rule 5: Start already stops VMs the lab doesn't use).

| VMs running | Labs | lite (1 CPU / 1 GB each) | standard (2 CPU / 2 GB each) |
|---|---|---|---|
| 1 | 2.1, 2.2, 2.4, 2.5, 2.6, 2.8, 2.9 | 1 GB | 2 GB |
| 2 | 2.3, 2.7 | 2 GB | 4 GB |
| 3 | 2.10, 2.11, 2.12 | 3 GB | 6 GB |

An 8 GB host on lite keeps ~5 GB for the OS, browser and devlab; a 16 GB host on standard keeps
~10 GB. On Windows (HCS) VM memory is reserved up front, so these are real numbers there.
Disk: each Module 2 VM grows to ~3 GB plus its `clean` snapshot; with Module 1's two VMs the
learner needs ~20 GB, inside doctor's 30 GB minimum. The README says "Settings → delete all devlab
VMs" frees it after a module.

### Engine / app changes found while designing
No change to the lab format, `VmProvider`, URLs or the CLI. Small changes:

- **E1 — Check survives an SSH lock-out.** In 2.11 (sshd/ufw), 2.3 (resolver) or 2.12 a learner can
  cut devlab's own SSH access. Today `check()` lets the `SshException` escape (error page, CLI exit
  3). New: per check script, an `SshException` becomes one FAIL item: "devlab could not log in to
  web1 over SSH. A firewall or sshd change may have locked it out; undo it from another terminal or
  click Reset." The other VMs' results are kept; the report fails (CLI exit 1).
- **E2 — Start says what it costs.** The Start/Reset log begins with "This lab uses 3 VMs: lb, web1,
  web2 (about 3 GB of memory)" (sum of `VmCatalog.spec` for the learner's profile), and VM
  creation says "Creating web2 (VM 3 of 3)". No blocking: doctor and Multipass's out-of-memory
  message already exist.
- **E3 — `LabCycleVmTest` filters.** `-Ddevlab.it.module=2` and a comma list in `-Ddevlab.it.lab`,
  for the CI split (D23). An empty selection skips instead of failing.
- **E4 — Lesson top bar with three VMs.** The VM switch already loops over `vms`; check that
  "lb | web1 | web2" plus links and the three buttons fit at 1000 px, fix the CSS if not.
  *Checked (2026-12-08, before the first 3-VM lab, with a temporary lab):* at 1000–1280 px the
  bar wraps to two rows (VM switch, state, link and buttons on the second), which is fine, but the
  bar was a shrinkable flex item of the full-height lab view, so the second row was squeezed back
  to 56 px and hidden under the terminal. Fixed with `flex: none` on `.lab-bar`; one row from
  about 1440 px.
- **Content helpers in `vm-lib/`** (copied to every VM, sourced by setup/check):
  `apt.sh` (`devlab_apt_install pkg…`: install from the local cache with `--no-download`, else
  `apt-get update` + install; lock timeouts as in `shop.sh`), `apps.sh` (go-hello / py-hello from
  the pinned `apps-v0.2.0` release with SHA-256, D22), `postgres.sh` (install, wait until ready,
  run SQL as `postgres`). `shop.sh` gets `devlab_apt_install` for Java.
- **Nothing runs on the host and no learner touches Multipass:** 2.6 is solved inside the VM (D20).

### Packages and network (D21)
Each lab starts from the `clean` snapshot, so whatever a setup installs is installed again at every
Start/Reset (and twice per lab in CI). Per-VM cloud-init files **pre-download** the module's
packages into the apt cache (`apt-get install --download-only`), so the cache is part of `clean`:
- web VMs: `nginx`, `openjdk-21-jre-headless`, `python3-flask`, `gunicorn`, `restic`, `lvm2`,
  `postgresql-client`;
- `lb`: `nginx`, `dnsmasq`;
- `db`: `postgresql`.

Learners still type `sudo apt install nginx` (2.1), `postgresql` (2.7), `dnsmasq` (2.3), `restic`
(2.5): the install is fast and works when the archive is slow. All from the Ubuntu archive
(official source; devlab still redistributes nothing). GitHub-hosted artifacts (`shop.jar`,
go-hello, py-hello) are downloaded by setup as today (D4), with SHA-256 checks.

### Values shared across VMs
No setup passes data from one VM to another (there is no VM-to-VM SSH, by design). Values two VMs
must agree on (2.7's DB password) are fixed constants of the lab, shown in the README; the checks
test real connections, so a constant password gives nothing away. Random answers stay per VM, as
in Module 1.

### CI (D23)
`labs-e2e.yml` becomes a matrix with one job per module (Module 1 ~15 min, Module 2 estimated
50–70 min: 4 VM creations + 12 labs at 3–5 min each with the apt cache). PRs that only touch
`labs/02-vms/**` run just the Module 2 job; engine, `vms/`, `vm-lib/` and workflow changes run all
modules; nightly runs all. The Module 2 job first frees runner disk (removes the preinstalled
Android/.NET/Haskell SDKs, ~25 GB): four VMs + snapshots need ~15 GB and the hosted runner's root
disk has ~14 GB free.

## Files
- create: `labs/02-vms/2.1-nginx-static-site/` … `2.12-site-down-3am/` — 12 labs (`lab.yaml`,
  `README.md`, `TUTORIAL.md`, `hints/1–3.md`, setup/check scripts, `solution/`, optional `files/`)
- create: `vms/lb.yaml`, `vms/web1.yaml`, `vms/web2.yaml`, `vms/db.yaml` — VM definitions (D19)
- create: `vms/web-cache-cloud-init.yaml`, `vms/lb-cache-cloud-init.yaml`, `vms/db-cache-cloud-init.yaml` — package pre-download (D21)
- create: `vm-lib/apt.sh`, `vm-lib/apps.sh`, `vm-lib/postgres.sh` — setup/check helpers
- change: `vm-lib/shop.sh` — Java through `devlab_apt_install`
- change: `labs/course.yaml` — module 2
- change: `apps/go-hello/main.go` (+ test) — optional `HOST` env (default: all interfaces, as today) (D22)
- change: `.github/workflows/apps-release.yml` — add `py-hello.tar.gz` (`app.py` + `requirements.txt`) (D22)
- change: `devlab-core/.../engine/DefaultLabEngine.java` — E1, E2 (+ tests)
- change: `devlab-core/src/test/.../LabCycleVmTest.java` — E3
- change: `devlab-app/.../templates/lesson.html`, `static/css/app.css` — E4, only if needed
- change: `.github/workflows/labs-e2e.yml`, `.github/scripts/vm-test-summary.py` — module matrix, disk cleanup (D23)
- change: `project.md` — §13 refined table, §17 D19–D24, §7 (VM list), §12.2 (labs-e2e matrix), §14 (M6)
- change: `README.md` — Module 2, hardware (up to 3 VMs, ~20 GB disk), v0.2
- change: `pom.xml` files — version 0.2.0 at release

## Steps (one PR each, in order)
1. **project.md** (architect): §13 Module 2 table from this plan, §17 D19–D24 as decided, §7, §12.2,
   §14 M6. *Done when:* owner approved; docs-only PR merged.
2. **Engine E1–E3** (senior-developer; security-reviewer for E1, it touches SSH error handling).
   E4 is checked in step 10, with the first 3-VM lab.
   *Done when:* tests below pass; `mvnw -B verify` green; Module 1 labs-e2e still green.
3. **CI split** (release-engineer): module matrix, PR path → module selection, disk cleanup step,
   summary per job. *Done when:* a manual run shows two jobs; Module 1 job green; Module 2 job
   skips cleanly while it has no labs; a PR touching only `labs/02-vms/**` starts only the
   Module 2 job.
4. **VMs + apt cache + spike** (lab-author): four VM files, three cache files, `vm-lib/apt.sh`,
   `shop.sh` change. (`course.yaml` module 2 moved to step 6, so the course page never shows an
   empty module and labs-e2e gets no Module 2 job before there are labs.) Spike recorded in this
   plan: cache survives in `clean` and `--no-download` installs work offline; `dm-snapshot` + LVM merge on a loop device work on
   the QEMU (CI, Linux, macOS) and HCS (Windows) kernels; three lite VMs + shop run on a 8 GB
   Windows host. *Done when:* all four VMs launch on lite locally and in CI with the cache present;
   lint green; spike results written down (if LVM fails anywhere, stop and re-open D20).
   *Status (2026-12-08):* done. Windows/HCS: all four VMs (see "Spike results (step 4)"). QEMU:
   the spike on `web2` in a one-off labs-e2e run (QEMU/KVM, see "(d)"). `lb`/`web1`/`db` first
   launch in CI with the step 6+ lab PRs, whose module 2 job creates them.
5. **Apps `apps-v0.2.0`** (senior-developer + release-engineer): go-hello `HOST`, py-hello tarball,
   `vm-lib/apps.sh` with pinned URLs + SHA-256. *Done when:* release published; `go test` and
   pytest green; the helper installs both apps on a real web1 and `/health` answers.
   *Status (2026-12-08):* done. `apps-v0.2.0` published (#30). `vm-lib/apps.sh` checked in a one-off
   labs-e2e run on a real `web1` (QEMU/KVM, throwaway lab, run 47922783672): both installs
   verified their SHA-256 and kept the files on a second call; go-hello with `HOST=127.0.0.1
   PORT=9001` listened on 127.0.0.1 only; gunicorn served py-hello on 127.0.0.1:9002; both
   `/health` answered UP; Reset brought back the clean VM. Security review notes for 2.4: units
   set `HOST` explicitly (a shell may export its own `HOST`), and IPv6 hosts go without brackets.
6. **Labs 2.1, 2.2** (web1, nginx, shop) + `course.yaml` module 2 (moved here from step 4).
   *Status (2026-12-08):* labs written; local results below, Module 2 CI job and review pending.
   Step 6 notes (Windows/HCS, Multipass 1.17, lite):
   - `LabCycleVmTest`: 2.1 green in 121 s (including creating `web1`), 2.2 green in 224 s. The
     first 2.2 run failed in Reset, not in the lab: Multipass `info` timed out (5 s) right after
     the VM started; the re-run was green.
   - Check run twice after solve gives the same result: 2.2 needs 15 s each time (the check stops
     `shop.service`, the trap starts it again and waits for health: still active, 0 restarts,
     still on 127.0.0.1). 2.1's probe file in `/var/www/acme` is gone after each run.
   - Edge cases: 2.1 served from `~/site-src` (home made traversable) fails only "serves from
     /var/www/acme"; a world-writable file and `listen 127.0.0.1:80` each fail their line.
     2.2 fresh state (shop on `*:8080`) fails "port 8080 does not answer on web1's address";
     `include proxy_params;` instead of four lines passes the header checks.
   - Details fixed while testing: 2.2's maintenance page is given (`~/maintenance.html`, checked
     by its text "Back in a few minutes"); checks find web1's address with `ip -4 addr` (the
     hosts block can be stale after a VM restart outside devlab); solve scripts restart nginx
     (on 1 vCPU a reload takes a few hundred ms before new workers answer).
   - Every TUTORIAL `run` block ran as `learner` on web1 (2.1: 27, 2.2: 33), at a 2 s pace. The
     first pass found two text bugs, now fixed: `systemctl cat` showed the drop-in only after
     `daemon-reload` (reordered), and the Python practice app needs ~1 s to listen (notes added).
   - After code review (PR #32): 2.2's header items no longer read `nginx -T`; the check captures
     the request nginx passes to shop (`tcpdump -i lo`, first segment to :8080 starting with
     `GET `, started before the request and killed/cleaned up by `cleanup` + trap) and expects
     `Host: shop.lab.internal` (the name it asked for), `X-Real-IP`/`X-Forwarded-For` = 127.0.0.1,
     `X-Forwarded-Proto: http`. Added `nginx -t` to 2.2; 2.1 also rejects a bind mount at
     `/var/www/acme`; both labs fail clearly if web1's address is not found; 2.2 setup purges and
     reinstalls nginx when it is already there (stock state without a snapshot restore);
     `devlab_wait_shop` uses `curl -m 5`. Re-run: both labs in one `LabCycleVmTest` run green in
     351 s (2.1 117 s incl. creating `web1`, 2.2 226 s). By hand on web1: `include proxy_params;`
     in `server` + one `proxy_set_header` in `location` → Host, X-Forwarded-For, X-Forwarded-Proto
     FAIL; four lines in `location` → PASS; `proxy_params` alone → PASS; headers added to the file
     but not reloaded → all four FAIL, PASS after reload; check twice → same result, 16 s each,
     shop active with 0 restarts, no `tcpdump` or temp files left; setup run twice on a solved VM
     (plus a stray `conf.d` file) → stock nginx, no drop-in, shop on `*:8080`; 2.1 with
     `~/site-src` bind-mounted on `/var/www/acme` → FAIL, real folder → PASS.
7. **Labs 2.3, 2.4** (dnsmasq on lb + web1; go/py services).
   *Status (2026-12-08):* labs written; local results below, Module 2 CI job and review pending.
   Step 7 notes (Windows/HCS, Multipass 1.17, lite):
   - `LabCycleVmTest`: 2.3 green in 319 s (including creating `lb` and `web1`), 2.4 green in 80 s.
     Both labs in one run with the final scripts (VMs existed): green in 201 s (2.3 112 s, 2.4 82 s).
   - 2.3 uses the D14 lists: setup `lb: setup-lb.sh` → `web1: setup-web1.sh`, check
     `lb: check-lb.sh` + `web1: check-web1.sh`, solve `solve.sh` (lb) + `solve-web1.sh`. lb gets
     web1's address from devlab's `/etc/hosts` block (the engine's list), web1 gets lb's the same
     way; each VM reads its own address from `ip -4 addr`. Both fail clearly if one is missing.
   - Deviations from the row (now in the table): 2.3 checks that systemd-resolved still owns
     `127.0.0.53:53` and answers there (task 5 of the README; read from `ss`, because with
     resolved's stub switched off a wildcard dnsmasq answers on `127.0.0.53` too); the unknown name
     is `nope-<random>.lab.internal` (no cache can answer it) and "NXDOMAIN" and "not forwarded"
     are two lines; web1's two name lines also need `/etc/hosts` without `lab.internal` names (an
     INFO line says so when they are there). 2.4 does the `kill -9` test for both apps (the README
     asks both to restart), and has no `files/` (the apps come from `vm-lib/apps.sh`).
   - Found while testing 2.3 (now in the TUTORIAL/hints): Ubuntu's dnsmasq service runs with
     `-r /run/dnsmasq/resolv.conf` because `/sbin/resolvconf` exists (it is `resolvectl`), and
     nothing writes that file, so out of the box dnsmasq has **no upstream** and answers unknown
     names `REFUSED`. So "no `local=`" fails the NXDOMAIN line, and the "not forwarded" line
     catches learners who add an upstream (`server=127.0.0.53` without `local=`: NXDOMAIN passes,
     forwarded fails). A dnsmasq started by hand (the TUTORIAL's practice server) does use
     `/etc/resolv.conf`, which the tutorial shows with `--log-queries`. Other findings: the
     service reads every file in `/etc/dnsmasq.d` (not only `*.conf`); systemd-resolved restarted
     while a wildcard dnsmasq holds port 53 logs "Turning off local DNS stub support" and never
     retries (hint 2); with resolved's stub off, resolved writes the uplink server into
     `stub-resolv.conf`, so lb still resolves; the practice log moved from `/tmp` to `/var/log`
     (`fs.protected_regular` stops root from reopening the `dnsmasq`-owned file in `/tmp`).
   - A `[Resolve]` drop-in's `DNS=` is a **global** server, and resolved also sends it names
     outside `~lab.internal` (in parallel with eth0's server; the global scope is always a default
     route). lb answers those `REFUSED`, eth0's server answers, lookups on web1 stay ~115 ms. So the
     check does not test "only lab.internal goes to lb"; a true per-link split needs a networkd
     drop-in for an interface whose name differs between HCS (`eth0`) and QEMU. The TUTORIAL says so.
   - IP changes: every `multipass restart` under HCS gave lb a new address (3 of 3). With
     `listen-address=<old ip>` dnsmasq fails at boot ("Cannot assign requested address");
     `bind-interfaces` picked up the new address that time (not always: see the review notes
     below, which switched to `bind-dynamic`). The README's restart note stands.
   - Wrong solutions, each failing only its own line(s): 2.3 dnsmasq installed but left failed on
     :53 (all lb lines but resolved, all web1 lines); no `local=` (NXDOMAIN; dnsmasq says REFUSED);
     `server=127.0.0.53` without `local=` (not forwarded); resolved stub off + wildcard dnsmasq
     (resolved line); web1 without the drop-in but the names in its `/etc/hosts` (both name lines +
     INFO; curl passes). Accepted: `listen-address=127.0.0.1,<ip>` + `address=/shop.lab.internal/<ip>`.
     2.4: go-hello without `HOST` (`*:9001`, loopback line); py-hello without `DynamicUser`/`User`
     (root, its "not root" line); go-hello without `Restart=` (restart line, 16-17 s, the trap
     starts it again, the same FAIL on a second Check, service active afterwards); `server_name
     go.lab.intenral` (go answer + health lines).
   - Check twice after solve: same result. 2.3: 1-2 s per script, no temp files or tcpdump left.
     2.4: 4 s; each run kills both apps once (`NRestarts` +1 each), both active afterwards.
   - Setup run again on a solved/changed VM: 2.3 lb back to "dnsmasq not installed", resolved
     drop-ins gone (also a `DNSStubListener=no` one), resolved on `127.0.0.53`; web1 drop-in and
     `lab.internal` lines in `/etc/hosts` gone; all lines FAIL except the resolved one. 2.4 in 8 s:
     units, sites and listeners gone, stock nginx; all lines FAIL except `nginx -t`.
   - Every TUTORIAL `run` block ran as `learner` (via `multipass exec … sudo -u learner -i`), at a
     2 s pace: 2.3 31 blocks (lb, web1, lb), 2.4 28 blocks on web1. Fixed on the way: the practice
     log path (above), "every file in `/etc/dnsmasq.d`", the global-DNS paragraph, and the 2.4
     practice unit renamed `practice` because `ps` cuts user names after 8 characters
     (`practic+`). One `multipass exec` of `systemd-run` didn't return on the host although the VM
     side had finished; the re-run returned at once (an exec quirk, not seen in the terminal).
   - After code review (PR #34):
     - 2.4 false PASS fixed: with the stock site removed and `server_name go.lab.intenral;`,
       nginx gave every name to the first `:80` block (go's file sorts first), so all lines
       passed. New line: a made-up `Host: other-N.lab.internal` must reach neither app (any status
       is fine). Re-tested on the solved VM: stock site off → only the new line FAILs; stock off +
       typo → only the new line FAILs (the go line passes, as the reviewer predicted); stock back +
       typo → go answer + health FAIL; own catch-all (`default_server`, `return 404`) + typo → go
       answer + health FAIL; catch-all + right names → all PASS. Hint 2 and the TUTORIAL mention a
       catch-all; a missing web1 address is now a clear FAIL.
     - 2.3: lb checks the alias itself (`dig @<lb> shop.lab.internal | tail -n 1` = lb). web1
       checks with tcpdump that its `lab.internal` questions really go to lb: a dnsmasq of web1's
       own (127.0.0.1:5353 + drop-in) answering both names passed every line before; now "web1
       asks lb" FAILs (and the INFO names the server web1 asks instead). lb answers names from
       `/etc/hosts` with TTL 0, so caches don't hide the question.
     - 2.3 INFO lines, tested: dnsmasq serving an old web1 address (hosts changed, dnsmasq
       restarted, hosts put back) → INFO on lb and web1 + FAIL; drop-in pointing at an old lb
       address → INFO naming it + FAILs (19 s, lookups time out); a real IP change happened during
       the test (`networkctl reconfigure eth0` gave web1 a new lease): the INFO said what to do,
       and the README fix (hosts synced, `systemctl restart dnsmasq`) made both checks pass.
       A setting made only with `resolvectl dns/domain eth0 …` passes (it works until the next
       reboot) with an INFO that no saved setting mentions `lab.internal` (looked for in
       `resolved.conf(.d)`, `/etc/systemd/network`, `/etc/netplan`; skipped when
       `/etc/resolv.conf` is a file of its own). Such a runtime per-link setting also survives
       `systemctl restart systemd-resolved` (`resolvectl revert` undoes it).
     - **`bind-dynamic` instead of `bind-interfaces`** (solution, hints, TUTORIAL): the first
       re-test ran solve.sh right after lb booted and dnsmasq never listened on lb's network address
       (it wasn't there yet when dnsmasq started; `bind-interfaces` only takes the addresses of
       that moment). With `bind-dynamic` it listened on the new address after `multipass restart`
       (new IP again). `bind-interfaces` stays accepted by the check (it tests what answers).
     - setup-lb.sh no longer ignores a failed `apt-get purge dnsmasq` (as for nginx; re-run on a
       solved lb: purged, `/etc/dnsmasq.d` gone, exit 0). TUTORIAL: `listen-address=` only with
       `bind-interfaces`/`bind-dynamic` (alone it still opens the wildcard socket); the accepted
       alternative tested earlier used `listen-address=127.0.0.1,<ip>` **with** `bind-interfaces`.
       The forwarding grep is case-insensitive (dnsmasq's 0x20 case randomisation). README: the
       "find out why" line softened; 2.4 names the address the check uses (`ip -4 addr`).
     - Re-runs: `LabCycleVmTest` both labs after the 2.4/2.3 changes: green in 291 s (2.3 200 s
       including creating `lb` and `web1`, 2.4 82 s); with the final scripts (VMs existed):
       green in 189 s (2.3 105 s, 2.4 76 s). Check twice after solve: same result (2.3 1-2 s
       per VM, 6 + 4 PASS lines; 2.4 4 s, both apps active).
       No `run` block changed (only text around them), so the TUTORIAL runs above still hold.
8. **Labs 2.5, 2.6** (restic, LVM snapshot).
   *Status (2026-12-08):* labs written; local results below, Module 2 CI job and review pending.
   Step 8 notes (Windows/HCS, Multipass 1.17, lite):
   - `LabCycleVmTest` with 2.3 (re-run for the nits below), 2.5 and 2.6: green in 358 s including
     creating `lb` and `web1`; with the final scripts (VMs existed): green in 264 s (2.3
     103 s, 2.5 82 s, 2.6 77 s).
   - **Disks that survive a VM restart.** 2.5's backup disk is an ext4 image loop-mounted from
     `/etc/fstab` (`loop,nofail`, as 1.2). 2.6's `vgdata` sits on a loop device, which no fstab
     line can attach before LVM: `devlab-vgdata-disk.service` (before `local-fs-pre.target`) runs
     `losetup` + `vgchange -ay vgdata`, the fstab line for `/srv/app` has
     `x-systemd.requires=` on it, and `/etc/modules-load.d` loads `dm-snapshot` at boot (setup also
     runs `modprobe dm-snapshot`). Tested with `multipass restart web1`: 2.6 with a snapshot taken
     (snapshot, mount and data back), 2.6 solved (PASS), 2.6 with a delayed merge (the merge runs at
     boot, then PASS), 2.5 solved (PASS); after every stop/start in `LabCycleVmTest` too.
   - **2.5 check without side effects.** It runs `backup.sh` twice in a private mount namespace
     (`unshare -m`), with `env -i HOME=/root LOGNAME=root SHELL=/bin/sh PATH=/usr/bin:/bin` and no
     stdin: (1) on a copy of `/backup/restic` bind-mounted over it, a marker file in `/srv/appdata`,
     and a wrapper bind-mounted over the restic binary that logs every restic command the script
     runs (so the forget policy is read from what ran, not from the script's text; `--keep-daily=7`,
     `-d 7`, `--prune` or a separate `prune` all count); (2) with an empty read-only tmpfs over the
     repo, where the script must exit non-zero. `/root/.cache` is a tmpfs in both. The trap removes
     the marker and the copy. Check twice after solve: same result, 4-5 s each, the real repo's
     snapshot IDs, file count and size unchanged, no marker or temp folder left.
   - Deviations from the row (now in the table): the password file passes with no group/other bits
     (600 or 400); cron counts in root's crontab, `/etc/crontab` or a `/etc/cron.d` file cron accepts
     (name of letters, digits, `-`, `_`; root's; not group/other-writable; ends with a newline),
     user root; added "exits non-zero when the backup fails" (task 3 of the README asks for it; a
     script ending in `echo done` without `set -e` passed everything before); the contract is
     compared with the signed version (the old repo has a December draft too, and its newest
     snapshot doesn't have the file, so `restore latest` doesn't work: `restic find`). 2.6: any
     snapshot whose origin is `app` counts (README asks for `before-upgrade`); added "the files are
     the originals" (inode numbers and ctimes recorded by setup): data copied back from a tar, or
     from the mounted snapshot followed by `lvremove`, passed every other line.
   - Wrong solutions, each failing its own line (others PASS): 2.5 password file 644; `backup.sh`
     leaning on `RESTIC_*` from root's `.bashrc` (works in `sudo -i`; fails the run line, the
     snapshot/restore lines, and the forget line with "(not seen: backup.sh stopped with an error
     before that)"), the same with a program in `/usr/local/bin` (exit 127, INFO with the error); no
     forget; forget without prune; `echo "backup finished"` last and no `set -e` (non-zero line
     only); cron at 14:30 (INFO shows the line), `/etc/cron.d/backup.cron` (INFO: cron ignores the
     dot), learner's crontab (INFO); contract from the December snapshot (INFO: draft) or garbled.
     `/etc/cron.d/restic-backup` passes. 2.6: upgrade without a snapshot + data back from a tar
     (snapshot line + originals line, INFO for each); merged but not remounted (mount line; the
     three data lines say "not checked"); snapshot taken after the upgrade (snapshot line + data
     lines); merge run while mounted (merge line, INFO "a merge is waiting"; `lvchange -an/-ay`
     then PASS); copy back from the mounted snapshot + `lvremove` (originals line only).
   - Found while testing: on Ubuntu, cron jobs get `/etc/environment`'s full `PATH` and `LANG`
     (cron's PAM config loads `pam_env`), not `/usr/bin:/bin`; what they lack is the shell's own
     variables. The check keeps the plan's stricter `PATH=/usr/bin:/bin` (the smallest any cron
     gives); README and TUTORIAL say so honestly. restic 0.16 keeps the **oldest** snapshot too while
     a `--keep-*` rule has counts left, so `forget --keep-daily 7` on two same-day snapshots keeps
     both; the TUTORIAL demonstrates `--keep-last 1` instead. LVM's poller looks every 15 s, so a
     merge that ran at boot (or after `lvchange -ay`) is finalized up to 15 s later: the check waits
     up to 20 s only while the device-mapper table shows `snapshot-merge`, not for a delayed merge.
     `dd` into the snapshotted practice volume showed no `Data%` change until flushed
     (`conv=fsync` in the TUTORIAL). `use_devicesfile=0` on these images, so the loop PV needs no
     devices-file entry.
   - Setup run again on a solved/changed VM (no snapshot restore): 2.5 in 8-10 s (restic purged,
     script, password file and cron jobs gone, backup disk rebuilt, contract missing; every line
     FAILs); 2.6 in 1-2 s (volume group rebuilt, upgrade log gone; only the upgrade line FAILs, as
     on a new VM).
   - Every TUTORIAL `run` block ran as `learner` in one shell (environment variables carry over, as
     in the terminal), at a 2 s pace: 2.5 36 blocks in 148 s (65 s of it waiting for the cron demo),
     2.6 27 blocks in 85 s; the lab's check afterwards was unchanged (2.6) and the README route from
     hint 3 then passed (both labs).
   - 2.3 nits from PR #34's re-review: `check-lb.sh` compares all `dig` addresses (`sort -u`) with
     web1's address, and the alias line the same way (was `tail -n 1`); a second web1 address gives
     its own INFO ("several addresses … only web1's own is right"). Both checks print an INFO when
     tcpdump never prints "listening on" (tested with `chmod -x /usr/bin/tcpdump`), so the FAIL that
     follows is explained. 2.3 check twice: same result, 1-2 s per VM.
   - After code review (PR #35):
     - shellcheck 0.11 SC1007 on `RUN_RC=  FAIL_RC= …` (one assignment per line now; no other
       `a= b=` lines in the new scripts).
     - 2.5 cron: a line in root's crontab with a user field (`30 2 * * * root /usr/local/bin/…`,
       cron runs a command named `root`) passed; now such lines don't count (the 6th field is a user
       name that isn't also a command, so `sync; …` still counts) and an INFO explains it.
     - 2.5 forget: the wrapper no longer `exec`s; it logs `exit code<TAB>arguments`. A forget counts
       only without `--dry-run`/`-n` and with exit code 0, a prune only with exit code 0; the INFO
       lists the commands with their exit codes and explains a dry run. Every `type -ap restic`
       path is wrapped (an INFO for one that isn't a restic binary, e.g. a snap launcher).
       `/backup/restic` is resolved with `readlink -f` before it is copied and mounted over (a
       symlinked repo was copied as the link). Leftover markers (and work folders older than
       10 min) from a killed check are removed first. A run stopped by `timeout 90` gets an INFO and
       doesn't count as "exits non-zero". INFO (not FAIL) when `backup.sh` can be changed by a user
       other than root.
     - 2.6: mounting the snapshot on `/srv/app`, running `upgrade-app` there, `lvremove` and
       remounting `app` passed every line; now only a log block whose mount source is
       `/dev/mapper/vgdata-app` and whose own `lvs` lines show a snapshot of `app` counts (INFO names
       the device it ran on). setup.sh stops with a friendly message when `/srv/app` is busy;
       `same_files` runs in a subshell in the INFO condition.
     - Re-tested on a new `web1`: `LabCycleVmTest` 2.5 + 2.6 green in 225 s (2.5 132 s including
       creating `web1`, 2.6 90 s); with the final scripts (`web1` existed): green in 168 s (2.5 82 s, 2.6 86 s). New cases, each failing only
       its own line: root crontab with `root` field (INFO); `forget … --prune --dry-run` (INFO);
       `forget … --group-by nonsense || true` (exit code 1 shown); 2.6 upgrade on the mounted
       snapshot (INFO). Accepted: `sync; backup.sh` in root's crontab, a separate `restic prune`,
       `/backup/restic` as a symlink (real repo unchanged, 6 files before and after), a leftover
       marker (removed). `backup.sh` owned by learner: INFO only. A hanging script: both runs stop
       at 90 s with an INFO each, check 182 s (lab timeout 240 s). Busy `/srv/app` on a setup
       re-run: "Can't unmount /srv/app … cd ~ … fuser -vm". All earlier wrong cases re-run: same
       results. Check twice after solve: same result (2.5 4-5 s, 2.6 0-1 s), real repo's snapshot
       IDs unchanged, no work folders left; after `multipass restart` both checks still PASS.
9. **Labs 2.7, 2.8** + `vm-lib/postgres.sh` (PostgreSQL).
   *Status (2026-12-08):* labs written; local results below, Module 2 CI job and review pending.
   Step 9 notes (Windows/HCS, Multipass 1.17, lite):
   - `vm-lib/postgres.sh`: `devlab_pg_install` (Ubuntu's `postgresql` through `devlab_apt_install`,
     then waits until `psql` as `postgres` answers), `devlab_pg_wait`, `devlab_pg_sql [-d DB] SQL`
     (as `postgres` over the socket, `-X -q -t -A`, `ON_ERROR_STOP`), `devlab_pg_purge` (purges
     every `postgresql*` package that is installed or left config files, and the data/config
     folders, so a setup run again starts from "not installed"). PostgreSQL 16.16 from the cache.
   - **2.7 design.** Setup `db: setup-db.sh` (purge only) → `web1: setup-web1.sh` (shop with
     `EnvironmentFile=/etc/shop/shop.env`, `postgresql-client`); check `check-db.sh` +
     `check-web1.sh`; solve `solve.sh` (db) + `solve-web1.sh`. The password `kettle-orbit-73` is a
     lab constant in the README and `shop.env` ("Values shared across VMs").
     - Restart churn: `Restart=on-failure`, `RestartSec=30`, `StartLimitBurst=5` in
       `StartLimitIntervalSec=600`. The shop fails ~12 s after each start (connection refused), so
       systemd gives up after ~3 minutes and the learner restarts it (the "Flyway never ran" case
       is real). The first try (`RestartSec=10`, 300 s) gave up ~85 s after a VM restart, before
       devlab's hosts sync; 30 s leaves time for that and for db's PostgreSQL. A manual start inside
       the 10 minutes is refused ("start request repeated too quickly"): TUTORIAL, hint 3 and the
       check's INFO say `systemctl reset-failed shop`.
     - Readiness within 120 s: Flyway's first start on lite web1 took ~15 s to "Started" (two
       migrations). The check waits up to 120 s only while the login from web1 works and systemd
       is starting/restarting the shop; failed or not logging in → no wait (check ~1 s).
     - `db` from web1 resolves through devlab's `/etc/hosts` block. pg_hba: the solution uses the
       **name** `web1` (PostgreSQL reverse-resolves the client address through db's `/etc/hosts`,
       which devlab rewrites at every Start, then forward-checks it), so a new address after a
       restart keeps working; `ADDRESS/32` passes too (the README says to update it after an IP
       change).
     - pg_hba checks, what is honest with two VMs: (a) **behaviour from web1**: `psql` with the
       password from `shop.env` logs in; the same with libpq 16's `require_auth=scram-sha-256` (the
       server really ran SCRAM; `md5` rules with a SCRAM-stored password pass, as PostgreSQL does
       SCRAM there); a wrong password gets "password authentication failed". (b) **behaviour from
       db's own network address** (the only other address we have): a login as `shop` with a wrong
       password, once with `sslmode=disable` and once with `sslmode=require` (see the review fixes
       below), must get "no pg_hba.conf entry" (or `reject`) both times; "password authentication failed" or
       a login means a rule covers more than web1 (0.0.0.0/0, a /24, samenet). (c)
       **`pg_hba_file_rules`** (the file as PostgreSQL parses it): no `host*` rule with `trust`, and
       no rule for shop with `all`/`samenet`/`0.0.0.0/0`/`::/0` or any mask other than `/32`
       (`/128`), loopback excluded; INFO when the file, or a file it includes, is newer than
       `pg_conf_load_time()` (not reloaded) or has errors. A non-allowed third address can't be
       tested without a third VM; (b)+(c) together catch every open rule we could think of, and (b)
       is what the running server does.
     - Other INFO lines: `listen_addresses` changed but not restarted (`pg_file_settings` row; it
       carries "could not be applied" in `error`), role without LOGIN/password/MD5 password, a
       superuser `shop`, database owner, shop gave up (with the `reset-failed` hint).
     - "Really on PostgreSQL": the shop's `MainPID` has an established connection to db:5432 (`ss`,
       IPv4-mapped peers matched too); with `DB_URL` commented out (H2) only that line fails.
   - **2.8 design.** Setup (db) installs PostgreSQL (or purges and reinstalls it when run again, so
     scratch databases and roles from a first attempt are gone too), creates role + database `shop`
     and the shop's two tables from `files/schema.sql` (a copy of the shop's V1 + V2 migrations;
     owned by `shop`), then writes orders and three dumps with `pg_dump -Fc` as `postgres`:
     4000 orders → dump 3 nights ago; every 97th deleted (cancelled) + 600 → dump 2 nights ago (the
     good one: 4559 rows, ids up to 4600, so `setval(count)` would be wrong); `Desk lamp` + `Water
     bottle` + 500 orders → last night's dump, cut to 55 % (`pg_restore -l` still lists everything,
     `pg_restore -f /dev/null` fails with "could not read from input file: end of file"; setup
     asserts both); 400 more orders; `DROP TABLE orders`. No random numbers: ids, products,
     quantities and times follow formulas, only the dates follow the setup day. Sizes 34.8 KB,
     39.2 KB, 23.6 KB (the broken one is the smallest: a clue, as is `/var/log/pg-backup.log`,
     where last night's run has no "done" line). `/var/backups/postgres` is `postgres` 755, dumps
     640. Answers (`answers.env`: dump names, "count md5" of orders for the old and the good dump,
     the new products, the OIDs of `products` and of the database) in `/var/lib/devlab/<lab>/`
     (700/600).
     - TOC on PostgreSQL 16.16, as the plan's risk asked: `orders` is six entries: `TABLE`,
       `SEQUENCE public orders_id_seq` (the `ALTER TABLE … ADD GENERATED BY DEFAULT AS IDENTITY`),
       `TABLE DATA`, `SEQUENCE SET` (the `setval`), `CONSTRAINT … orders_pkey`, `FK CONSTRAINT …
       orders_product_id_fkey`. `pg_restore -t orders` gives only `TABLE` + `TABLE DATA` (the CHECK
       on quantity comes with `TABLE`): no identity, no keys. `grep 'public orders'` on the list
       selects exactly the six.
     - The insert line runs, as `postgres`, `begin; set local role shop; insert … (no id); rollback`,
       so it also catches a table owned by `postgres` (`pg_restore --no-owner`); `nextval` isn't
       rolled back, so the trap puts the sequence back with `setval(seq, last_value, is_called)`
       (tested: `4600|t` and `1|f` unchanged after two checks, row count unchanged).
   - Wrong solutions, 2.8 (each after setup was run again on the VM, 13 s): `pg_restore -t orders`
     → PK, FK and insert lines (INFO: "lost its identity … separate SEQUENCE entry"); the truncated
     dump through a list → rows (INFO "orders is empty … pg_restore -f /dev/null"), PK, FK (the
     restore stops at the read error); the older dump → rows only (INFO names it); no `SEQUENCE SET`
     → insert only (INFO: "already taken … ids up to 4600 … SEQUENCE SET"); `--no-owner` → insert
     only (INFO: owner postgres); `pg_restore --clean --if-exists` of the whole dump → new products +
     same-table lines (INFO); `dropdb` + `pg_restore -C` → the same two lines (INFO: the database is
     new). Check 0.4-0.5 s; twice in a row the same result; after `multipass restart db` still
     7 PASS.
   - 2.6 follow-up from PR #35's re-review: `upgrade-app` logs `RUN|time|source|mounted|app`, the
     device numbers (major:minor) of the file system on `/srv/app` (`mountpoint -d`) and of
     `/dev/vgdata/app` at that moment (`stat -L -c %Hr:%Lr`); a run counts when the two are equal,
     whatever name was used to mount it (the check compared the string `/dev/mapper/vgdata-app`
     before). Both numbers come from the same moment, so a different device-mapper minor after a
     reboot doesn't matter. The 2.5 wrapper remark: left as it is (nothing trivial to change).
   - Wrong solutions, 2.7 (db solved by `solve.sh`, then one thing changed; "cascade" = lines that
     can't pass without the earlier one, marked "(not checked: …)" where the check can't tell):
     `host all all 0.0.0.0/0 trust` → trust + only-web1 lines (db, INFO with the line number and
     "got in, with a wrong password"), SCRAM + wrong-password lines (web1, INFO "trust rule");
     `host all all 0.0.0.0/0 md5` → only-web1 only; `host shop shop <db's /24>` → only-web1 only
     (the login from db's address reached the password step); rule added but not reloaded →
     INFO "changed after PostgreSQL last read it" + web1 login (INFO shows "no pg_hba.conf entry
     for host …"); `listen_addresses` left at `localhost` → listen line + INFO, web1 cascade
     ("Connection refused"); `listen_addresses = '*'` reloaded but not restarted → listen line +
     INFO "needs a restart"; role without password → role line (INFO), web1 login + shop cascade;
     wrong password → web1 login + shop cascade (INFO "password authentication failed"); database
     owned by postgres → owner line (INFO); shop never restarted after it gave up → Flyway line (db,
     INFO "restart it on web1") + readiness/connections/products (web1, INFO "failed … reset-failed");
     `DB_URL` commented out (shop on H2) → connections line only. Accepted: `web1/32`-style address
     instead of the name, `md5` for web1 only (PostgreSQL still runs SCRAM for a SCRAM password).
   - 2.7 timings and state: setup run again on solved VMs: db 3.5 s (PostgreSQL purged; the db check
     then says "PostgreSQL is installed" FAIL and stops), web1 1.6 s (unit and env file back, shop
     crash-looping); the shop gave up 3 min 18 s after setup ("Start request repeated too quickly").
     Database owned by `postgres` from the start: Flyway fails with "permission denied for schema
     public" (owner line + INFO, Flyway line, shop lines). Check twice after solve: same result
     (web1 6 PASS ~0.7 s, db 7 PASS ~0.4 s), shop active, `NRestarts` 0. The check list runs web1
     first: run db-first right after a learner's `systemctl restart shop`, the db check saw no
     tables yet while web1's then waited 17 s for the shop (fixed by the order).
   - Restart mid-lab: `multipass restart devlab-db devlab-web1` gave both new addresses; after the
     hosts block was synced (as devlab does at Start) every line passed, the shop with 0 restarts,
     the `web1` name rule unchanged. Memory with PostgreSQL + shop (lite): web1 570 MB used /
     325 MB available of 896, db 326 / 569; db with 2.8's data 320 / 575.
   - Every TUTORIAL `run` block ran as `learner` (`sudo -u learner -i`, 2 s pace). 2.7: 36 blocks in
     97 s from the starting state made by running both setup scripts again (db, web1 for "From
     web1" and "The shop on web1", db again to clean up); exit codes other than 0 only where the
     text expects them (the `reject` rule, `pg_hba.conf rejects connection`; `pg_isready` "no
     response"; the shop not running). Fixed on the way: `ss` shows only `127.0.0.1` on these VMs
     (no `[::1]`), and the `pg_settings` example now shows a `sighup` setting (`log_line_prefix`).
     After the tutorial the checks were as before it (no practice role, rule or database left);
     hint 3's route as `learner` then passed all 13 lines, the shop ready ~16 s after its restart.
     2.8: 29 blocks in 77 s on db in the lab's starting state (non-zero only for the broken dump and
     the duplicate key, as the text says); the check was unchanged afterwards, and hint 3's route
     as `learner` (each dump through `pg_restore -f /dev/null`, `grep 'public orders'` list, `-L`)
     passed all 7 lines.
   - `LabCycleVmTest` with 2.6, 2.7 and 2.8 (final scripts, VMs created earlier in this step):
     green in ~350 s (2.6 104 s, 2.7 164 s, 2.8 81 s). Before that, separately: 2.8 green in 133 s
     including creating `db`; 2.7's first run (creating `web1`) found two check bugs (`boolean ||
     text` gives `true`, not `t`; `runuser` is in `/usr/sbin`, not on the stripped `PATH`), and the
     first combined run found an off-by-one in the 2.6 follow-up (fields 5/6 instead of 4/5), both
     fixed before the green run. 2.6 by hand after the fix: the snapshot mounted on `/srv/app`
     during the upgrade logs `252:3|252:0` → FAIL + INFO; the right way logs `252:0|252:0` → PASS.
   - **Fixes from PR #36's code review** (VMs `db` and `web1` created again through devlab by the
     real-VM test, deleted at the end):
     - CI shellcheck SC2153 (`OLD_ORDERS` from the sourced `answers.env` looked like a misspelling
       of `GOOD_ORDERS`): 2.8's check declares the sourced names after `source`
       (`: "${OLD_ORDERS:=}" …`). No other new script sources a file with variables.
     - 2.7 false PASS: Ubuntu's cluster has `ssl = on`, and psql's default `sslmode=prefer` tries
       SSL first and then without, printing both answers; with `hostssl shop shop <db's /24>` the
       first said "password authentication failed", the second "no pg_hba.conf entry", and the
       "refused" grep won. Now two probes (`sslmode=disable`, `sslmode=require`), each classified
       "open" first (logged in, or "password authentication failed"); the line needs both refused
       ("server does not support SSL" counts as refused for the SSL probe, when `ssl = off`). The
       static part also flags a rule for shop with a mask other than `/32` (`/128`), loopback
       excluded; INFO lines name `file:line` (include files too). Tested: `hostssl` and
       `hostnossl shop shop <db's /24>` → only-web1 FAIL (static INFO + the probe with resp.
       without SSL "got through to the password step"); `hostssl`/`hostnossl shop shop <db's
       IP>/32` (passes the static part, like a rule for some third machine) → FAIL from the probe
       alone; `host … /24` → FAIL (both probes); the solution → PASS; `hostssl shop shop web1` →
       all PASS (web1's psql and the shop use SSL); the solution with `ssl = off` → 7 db PASS;
       `hostssl` with `ssl = off` → INFO "hostssl record cannot match because SSL is disabled" (a
       reload keeps the old rules) and web1's login line fails; the rule moved into
       `include hba-extra.conf`, then that file touched → PASS + INFO naming that file.
     - 2.8's rows line no longer names the good dump or its row count ("the newest dump that
       works"); the INFO for the older dump still names that one.
     - Timeouts: `devlab_pg_sql` sets `PGOPTIONS='-c lock_timeout=5s -c statement_timeout=30s'`
       (unless the caller set `PGOPTIONS`); `devlab_pg_wait` gives each attempt
       `PGCONNECT_TIMEOUT=5` and counts real seconds. 2.8's check first tries
       `LOCK TABLE … IN ACCESS SHARE MODE` with a 2 s lock timeout on `orders` and on `products`; a
       table held by an unfinished transaction isn't read (lines "not checked: a transaction that
       isn't finished holds orders") and an INFO names the session (pid, user, state). A learner's
       psql idle in `BEGIN; DROP TABLE orders;` holds `products` too (the foreign key): the check
       ends in 4.3 s with that INFO (7.3 s in a first version that probed only `orders`: the
       products query ran into the 5 s lock timeout). `LOCK TABLE products` held → the insert and
       new-products lines "not checked", 2.3 s. After the session ended: 7 PASS, sequence
       `4600|t`, 4559 rows.
     - Nits: `postgres.sh` documents "trusted SQL only" for `devlab_pg_sql` and that
       `devlab_pg_install` doesn't create a missing cluster; 2.7's db setup timeout is 600 s (the
       apt lock wait alone is 300 s); 2.7 README: `listen_addresses` naming db's address stops
       PostgreSQL from starting after an address change; 2.7 TUTORIAL explains `hostssl` /
       `hostnossl`; 2.8 README: the foreign key must be validated (a `NOT VALID` one → FK line FAIL
       + INFO "VALIDATE CONSTRAINT", tested); 2.6's check judges an old-format log line
       (`RUN|time|source`, no device numbers) by the source name as before (tested on web1 with
       mawk: right way PASS, snapshot mounted FAIL + the old INFO).
     - Check twice after the fixes: 2.7 web1 6 PASS, db 7 PASS (0.2-0.5 s), shop active with 0
       restarts; 2.8 7 PASS twice (0.4 s), sequence and rows unchanged.
     - `LabCycleVmTest` after the fixes: 2.6, 2.7, 2.8 green in 469 s, creating `web1` and `db`
       on the way (2.6 124 s, 2.7 255 s, 2.8 82 s); 2.8 again after its last check change (the
       `products` lock probe), on a new `db`: green in 140 s. (A run on the `db` left from the
       manual tests failed at solve: devlab "continued where you left off" with `orders` already
       restored by hand. A test-state artefact, not a lab bug; the VM was deleted and created
       again.)
10. **Labs 2.9, 2.10** (deploy script; 3-VM load balancer).
    *Status (2026-12-08):* labs written; local results below (Windows/HCS, Multipass 1.17, lite;
    the owner's own `web1` (2 GB, standard) was reused with the owner's approval, so the test ran
    with `-Ddevlab.it.home` set to a folder holding the app's SSH key: the default `~/.devlab-it`
    key can't log in to a VM the app created). Step 10 notes:
    - `LabCycleVmTest`: 2.10 green in 299 s including creating `lb` and `web2`; 2.9 green in 101 s;
      both labs with the final scripts (VMs existed): green in 289 s (2.9 72 s: Start resumed,
      `web1` was still marked for 2.9 after the manual tests; 2.10 211 s).
    - **CI failure on PR #39 (2.10 "web1 back within 30 s"), fixed.** The check removed its iptables
      rules by turning `iptables -S` lines into `-D` commands, but `-S` prints the comment in quotes
      (`--comment "devlab-2.10-check"`), the quotes stayed part of the word, and `-D` said "Bad
      rule". The REJECT rule stayed, so web1 never came back (and the trap and setup couldn't remove
      it either). Now rules are deleted by number (`iptables -L OUTPUT --line-numbers`, matched on
      `/* devlab-2.10-check */`), in the check and in setup-lb.sh. Tested: a leftover rule is gone
      after setup; no rule left after any check run.
    - shellcheck from CI: SC2209 (`ORIG_KIND='link'` etc. quoted), SC2054 (the strace `-e` value
      quoted as one word).
    - **2.9 releases.** No new download: setup installs go-hello (D22) into
      `/var/lib/devlab/<lab>/build` and copies it to `releases/1.0.0/app` and `1.1.0/app` with
      `hello-release X.Y.Z` appended (an ELF program ignores trailing bytes), so the check reads the
      release of hello's main process from `/proc/PID/exe` (also for a copied folder or a deleted
      file). `1.2.0/app` was first a bash script that crashed after 2 s; since the review it keeps
      running and only `/health` fails (see the review fixes below). `hello.service`:
      `ExecStart=/opt/hello/current/app`, `DynamicUser`, `Restart=on-failure`, `RestartSec=2` (a 4 s
      crash cycle stays under the start limit). Checksums in `/var/lib/devlab/<lab>/releases.sha256`
      → INFO when a release was changed. strace 6.8 is in the 24.04 image already (setup's
      `devlab_apt_install strace` is a no-op).
    - **2.9 check.** Runs deploy with `env -i` + sudo's `PATH`, `</dev/null`, `timeout -k 5 90` (30
      for unknown versions), under `strace -f -o … -e 'trace=unlink,unlinkat,rmdir,rename,renameat,renameat2'`.
      Each step starts from a release the check sets up (switch + restart + health): 1.0.0 before
      `deploy 1.1.0`; 1.1.0 before `deploy 1.2.0` and again before `deploy 9.9.9` (found in testing:
      with no rollback, the crash-looping 1.2.0 got new main PIDs from systemd and failed the
      "nothing changed" line). "Runs release X" is judged on the main PID when deploy returns (after
      systemd's executor has exec'd the program, ≤ 2 s). (The rollback line first accepted a copied
      folder; since the review it needs a symlink.) The trap restores `current`
      exactly (the link text, or a folder kept aside in `/var/lib/devlab/<lab>/current-saved`) and
      the release that ran before: tested with a copied folder (same inode and a file of the
      learner's back) and with "switched to 1.0.0 but 1.1.0 still running" (both back as they
      were). The check's deploy runs write to `/var/log/deploy.log` through the learner's script;
      the lines stay, an INFO says how many, and the README says so.
    - **`ln -sfn` on 24.04 (coreutils 9.4) is atomic**: strace shows `symlinkat(…"cur") = EEXIST`,
      `symlinkat(…"CuzRS8vr") = 0`, `renameat(…"CuzRS8vr"…"cur") = 0`, so the check accepts it
      (tested: all PASS). Hint 2 and the TUTORIAL say so and show it with strace; `rm` + `ln -s`
      shows the `unlinkat` of `current`.
    - **2.9 wrong solutions** (each on the solved VM, one change to the solution's script): no
      rollback → rollback line (INFO current → 1.2.0); switch back with neither restart nor health
      wait → rollback line (INFO "hello ran none … restart after switching back"); health via
      `systemctl is-active` → 1.2.0 exit + rollback lines (INFO "exited with 0 … never answers");
      no version check → unknown line (INFO restarted); only `[ -d releases/$v ]` → unknown line
      (`deploy` with no version switched to `releases/`, INFOs); `rm` + `ln -s` → one-step line
      (INFO with the `unlinkat`); `rm -rf current; cp -a` → symlink + one-step lines; `mv` without
      `-T` → 1.1.0 link + runs lines and the 1.2.0 exit line (it never switches; INFO "the switch
      didn't happen … mv without -T"); rollback to a fixed 1.0.0 → rollback line; no log and a log
      line without the version → log line; 1.1.0 copied over 1.2.0 → 1.2.0 exit + rollback lines
      (INFOs "release 1.2.0 was changed"). Accepted (the outcome is right): `ln -sfn` straight onto
      `current`; a single `curl` right after the restart (go-hello listens before curl asks); a
      rollback without restart that still waits for health (systemd's `Restart=` starts the crashed
      app again from the switched link within 4 s).
    - 2.9 Check twice after solve: same result, 31-33 s each (the 1.2.0 deploy waits 30 s), `current`
      and the running 1.0.0 back, no work folders. Restart mid-lab (`multipass restart`, hosts synced):
      `current` → 1.1.0 kept, all PASS. Setup again on the solved VM: 2 s, deploy and log gone,
      current → 1.0.0, check FAILs from the first line.
    - **2.10 layout.** D14 lists: setup `lb: setup-lb.sh` → `web1: setup-web.sh` → `web2:
      setup-web.sh` (same file, enables the app only on web1); check `check-web.sh` on web1 and web2
      (enabled + active + answers on its own address) then `check-lb.sh`; solve `solve.sh` (lb) +
      `solve-web2.sh`. go-hello already answers `Hello from go-hello on <hostname>`.
    - **2.10 check.** Requests go to lb's own address (`ip -4 addr`), as the Open-site button does.
      Order: 20 requests (both servers) → REJECT on web1 (10/10) → web1 answers again within 30 s
      (needed: after REJECT nginx avoids web1 for `fail_timeout`, and a DROP test in that window
      would pass with the default 60 s connect timeout) → DROP (10/10, each < 3 s; `curl -m 4`). A
      round stops after 3 unanswered or slow requests. The trap removes the rules and waits until web1
      is used again, so a second Check starts the same way. The failover lines run when web2
      answers lb directly (not only when it got requests: with `ip_hash` or `backup` nginx still
      fails over to it) and when some request reached web1 or web2 through lb.
    - **2.10 wrong solutions** (lb solved, one change): default `proxy_connect_timeout` and `5s` →
      DROP line (times `0.00 4.00 0.00 4.00 …`, INFO); `proxy_next_upstream off` → REJECT (one 502)
      and DROP (one 504) lines; `fail_timeout=60s` → back-in-use line, DROP "not checked" (check
      60 s); `ip_hash` and `web2 … backup` → 20-requests line only (INFO "web2 answers lb directly,
      but nginx sent it none"); stock site still default + site `server_name lb` → 20-requests line
      only (INFO; the failover tests then use `Host: lb`); edited but not reloaded → 20-requests
      line + failover "not checked" (INFO naming the changed file); web2 running but not enabled →
      web2's enabled line only (INFO); web2 stopped → web2 lines, 20-requests line, failover "not
      checked: web2 doesn't answer lb" (nginx served all 20 from web1).
    - 2.10 Check twice after solve: same result, 25 s each (`0.00 1.00 0.00 …`: one request waits
      the 1 s connect timeout), no rules left. Restart mid-lab: all three VMs got new addresses
      (lb .118 → .140, web1 .90 → .108, web2 .19 → .80); after the hosts sync the web lines PASS, lb
      FAILs with 502/504 and the INFO "devlab updated the addresses in /etc/hosts after nginx last
      read them … reload nginx"; after `systemctl reload nginx` all PASS. Setup again on the solved
      VMs (plus a leftover tagged rule): lb 8 s (rule gone, stock nginx), web1 1 s, web2 0 s (app
      disabled and stopped); the starting state's lines.
    - Every TUTORIAL `run` block ran as `learner` in one shell (2 s pace): 2.9 29 blocks in 70 s on
      web1 from the starting state; 2.10 21 blocks in 54 s on lb. Non-zero only where the text
      expects it (curl to web2 refused; curl giving up after 5 s in the DROP demo). Output matched
      the text (A/B alternation; `000 5.00` every other request with DROP; all `200` with REJECT;
      `active`/`activating` for the crashing build; `mv -T` and `ln -sfn` renames). The 2.10 text
      had said "Connection refused", but curl 8.5 says "Couldn't connect to server" (reworded).
    - **Memory, 3 VMs** (lb + web2 lite, the owner's web1 standard): `vmmem` private 1026 MB per lite
      VM and 2052 MB for web1; host free 12.07 GB with web1 alone, 9.4-9.5 GB with all three running
      the lab (32 GB host), so ~1.3 GB per lite VM including Multipass. Inside: lb 303 MB used /
      592 MB available (of 896), web2 279 / 616, web1 352 used. Three lite VMs ≈ 3.8 GB on the host,
      as in the step 4 spike.
    - **Fixes from PR #39's code review** (all re-tested on the VMs, same setup as above):
      - *"current is never missing" (blocker).* The old pattern flagged only an unlink/rmdir of any
        `*/current`; `mv current previous && ln -s … current` passed. Now strace writes one file per
        process (`-ff -o`, so no `<unfinished …>` split hides a call) and the line fails on a
        successful `unlink`/`unlinkat`/`rmdir` of `/opt/hello/current` (or a bare `current`/`./current`)
        and on a successful `rename`/`renameat`/`renameat2` whose *source* is it (except
        `RENAME_EXCHANGE`). Tested: mv-away → FAIL with `renameat2(… "/opt/hello/current", …
        "/opt/hello/previous", RENAME_NOREPLACE) = 0` in the INFO; `rm` + `ln -s` → FAIL
        (`unlinkat`); `ln -sfn` straight onto `current` and the solution → PASS.
      - *sudo's environment.* `env -i` now also passes `SUDO_USER=learner`, `SUDO_UID`, `SUDO_GID`,
        `SUDO_COMMAND`, `MAIL`, `TERM=dumb` (what `sudo` sets), so a `log "… by $SUDO_USER"` under
        `set -u` works: tested, all PASS. README says "only the variables sudo sets".
      - *Exit 124/137.* "The check stopped it" is decided from the elapsed time measured around the
        run (≥ limit − 0.3 s), not the exit code. Tested: a deploy that rolls back correctly and
        ends with `exit 124` → all PASS; a deploy that sleeps 200 s in its health wait → "still
        running after 90 s and the check stopped it" (check 188 s).
      - *Rollback must be a symlink.* The copied-folder exception (`holds`) is gone: both rollback
        lines need `current` to be a symlink to the old release. Tested: rollback by
        `rm current; cp -a "$previous" current` → both rollback lines + the one-step line FAIL (INFO
        "current is a folder, not a symlink").
      - *Rollback target (new step).* From 1.0.0, `deploy 1.2.0` must go back to 1.0.0. Tested:
        "previous = newest release below the new one" (`sort -V`) → only the new line FAILs, INFO
        "go back to the release current pointed to before the switch, not to the newest one below
        1.2.0"; a hard-coded 1.0.0 → only the from-1.1.0 line FAILs.
      - *1.2.0 now only fails its health check.* `files/app-1.2.0.py`: Python 3 from the image
        (`http.server`, no download), logs a failed migration to the journal, keeps running
        (systemd `active`), answers `503` with `{"status":"DOWN",…}` on `/health` and on `/`.
        ~20 MB RSS. Tested: `systemctl is-active` loop, `sleep 3; is-active` and `curl` without
        `-f` → "deploy 1.2.0 exits with an error" + both rollback lines FAIL (INFO "exited with 0
        … 1.2.0's /health answers 503 (the service is active: only /health shows it is broken)").
        A rollback that switches back and waits for health without a restart now FAILs both rollback
        lines (1.2.0 doesn't crash, so systemd never restarts it; it was accepted before). A single
        `curl -f` right after the restart (no loop) passes: go-hello 1.1.0 listens before curl asks,
        and 1.2.0 (Python) isn't listening yet, so curl fails and the script rolls back, the
        right outcome for these releases. It would be fragile with a slower app; the README asks
        to wait up to 30 s and the TUTORIAL teaches the loop, but the check can't tell the two
        apart without a slow-starting good release. README, TUTORIAL ("A build that runs but
        doesn't work": `systemd-run` on port 8097, `is-active` stays `active`, `curl -w
        '%{http_code}'` shows 503, `curl -f` exits 22, the journal shows the migration error),
        hints 1-2, project.md §13 and this plan's table say so.
      - *Timeout.* Five deploy runs (90 + 90 + 90 + 30 + 30 s, each + 5 s to kill) plus five
        `start_release` waits of ≤ 30 s: 505 s worst case, so `timeoutSeconds: 600` (was 360); a
        working script takes ~62 s.
      - *Trap and the starting state.* If hello was `active` or `activating` (crash-looping) before
        the check, the trap starts it again (a numbered release from its own link first, anything
        else with a plain restart), so a crash loop goes on as before; stopped or failed stays
        stopped. Tested with `current` → a release that exits after 2 s: before and after the check
        `active`/`activating` alternating, `current` unchanged; with hello stopped: still stopped.
      - *Stale `current-saved`.* Setup deletes `current-saved*` and old `check.*` work folders. The
        check renames a leftover `current-saved` to `current-saved.stale-<time>` with an INFO and
        never puts it over today's `current`; old `check.*` folders are deleted. Tested: a check
        SIGKILLed after 20 s while `current` was the learner's copied folder → the next check
        said so, kept today's `current` (a symlink the deploy made) and the learner's folder was in
        the stale copy (same inode, the learner's file inside).
      - 2.9 wrong solutions re-run (each ~60 s): mv-away, copy-rollback, `sort -V` previous,
        fixed 1.0.0, `is-active`, `sleep 3; is-active`, `curl` without `-f`, no rollback, rollback
        without restart, no version check, `-d`-only check (with `version=${1:-}`: `deploy` with no
        version switched to `releases/` and ran > 30 s), `rm` + `ln -s`, `mv` without `-T`, no log, log
        without the version, 1.1.0 copied over 1.2.0, hang → each fails only its own lines with the
        INFOs above. Accepted: `ln -sfn` straight, single `curl`, `$SUDO_USER` in the log, exit 124
        after a correct rollback. Solved: all PASS, 62 s, twice in a row the same.
      - TUTORIAL as `learner` from the starting state: 31 blocks, all exit 0, 71 s.
      - *2.10 keepalive (should fix 4).* With `keepalive 8` in the upstream (HTTP/1.1, `Connection
        ""`) and the default `proxy_read_timeout`, a request sent on a connection to web1 that was
        already open waited past curl's 4 s under DROP: DROP line FAILs, times `0.00 4.00 0.00 1.00
        …`; the INFO now names `proxy_read_timeout`/keepalive next to `proxy_connect_timeout`, and
        hint 2 says it in one sentence. With `proxy_read_timeout 1s` added: all PASS.
      - *2.10 the learner's own rules (nit 11).* Untagged `DROP`/`REJECT` rules in `OUTPUT` with
        web1's address get one INFO each with the matching `sudo iptables -D …` command; the check
        never removes them. Then "web1 doesn't answer lb" names that rule (not go-hello) and the
        three failover lines say "not checked: your own firewall rule blocks web1". Tested with
        `iptables -I OUTPUT -d <web1> -p tcp --dport 8080 -j DROP`: 20-requests line FAIL (web1 0,
        web2 20) + those INFOs, 8 s.
      - 2.10 solved: 25 s, twice in a row the same (`0.00 1.00 0.00 …`), no rules left.
      - `LabCycleVmTest` (both labs, `lb` and `web2` created again, `web1` reset from `clean`): green
        in 508 s (2.9 122 s, 2.10 372 s); both again after the last check-lb change: green in
        366 s (2.9 139 s, 2.10 213 s, VMs existed). (A 2.10-only run right after the manual tests
        failed "check must FAIL before solving": Start resumed the solved lab because the VMs were
        still marked for 2.10, the same test-state artefact as in step 9; not a lab bug.)
      - Memory with lb + web2 (lite) and the owner's web1 (standard) running 2.10: `vmmem` 1026 /
        1026 / 2052 MB, host free 9.60 GB of 31.68; inside lb 297 MB used / 598 available, web2
        281 / 614, web1 323 used, as before.
11. **Labs 2.11, 2.12** (hardening on 3 VMs; boss incident).
    *Done when (steps 6–11, each):* every lab of the PR passes the real-VM cycle locally and in
    the Module 2 CI job; lint + shellcheck green; TUTORIAL `run` blocks run on a real VM as
    `learner`; check clicked twice in a row gives the same result (state restored by `trap`);
    code-reviewer approved.
    *Status (2026-12-09):* labs written; local results below (Windows/HCS, Multipass 1.17, lite
    `lb`/`web2`/`db` created by the test, the owner's standard `web1` reused with approval,
    `-Ddevlab.it.home` set to a folder holding the app's SSH key, as in step 10). Step 11 notes:
    - **Reuse (2.11 starts where 2.10 ended).** `vm-lib/apps.sh` gained `devlab_go_hello_unit`
      (2.10's `go-hello.service`) and `devlab_hello_lb_site` (2.10's finished lb site); 2.10's
      `setup-web.sh` and `solution/solve.sh` use them, 2.11's `setup.sh` too. One `setup.sh` and
      one `check.sh` serve all three 2.11 VMs (they branch on the hostname).
    - **2.11 legacy drop-in.** `10-legacy.conf` also sets `KbdInteractiveAuthentication yes` (the
      other password path with `UsePAM yes`), so the `kbdinteractiveauthentication no` line is a
      real task, not free. Cloud image drop-ins `50-cloud-init.conf` / `60-cloudimg-settings.conf`
      (`PasswordAuthentication no`) sort after it and lose. Tested: `sshd -T` shows
      `passwordauthentication yes`, `permitrootlogin yes`, `kbdinteractiveauthentication yes`,
      `x11forwarding yes`, `maxauthtries 10`; a new connection is offered
      `publickey,password,keyboard-interactive`.
    - **2.11 check, beyond the table.** (1) "the running sshd offers only `publickey`":
      `ssh -v -o PreferredAuthentications=none learner@127.0.0.1` prints what the running daemon
      offers (sshd passes its loaded config to each connection, so a changed file that wasn't
      applied shows). (2) The default-deny test: each web check starts a transient unit
      (`systemd-run -p DynamicUser=yes -p RuntimeMaxSec=120 python3 -m http.server … 9123`), and
      lb's check (last) must not reach it. Checks run one VM after another, so the listener must
      outlive the web check; it stops by itself after 120 s (180 s and a new one per Check since
      the review, see below). (3) Port 22 open from lb, and 22 + 80
      on lb open from web1/web2. (4) ufw `ENABLED=yes` (starts at boot). The `check` helper runs
      its test in a new `bash -c`, so functions aren't visible there: every result is computed in
      the script first (found in the first VM run: all `open_port` lines were false).
    - **devlab keeps working; lock-outs (real devlab: the app jar with the test home + the CLI).**
      Solved 2.11 with ufw on: `devlab check` all PASS in 19 s. `PermitRootLogin no` on web2 +
      restart ssh → the check reports E1 for web2 ("devlab could not reach web2 over SSH … undo it
      if a terminal to web2 is still open, or click Reset"), the 13 other lines still count;
      undone from an open session → solved again. ufw without 22 on web1 → E1 for web1 plus lb's
      "port 22 doesn't answer on: web1" (check 37 s, the SSH connect timeout); `devlab start` then
      fails with "Cannot connect to VM 'web1' over SSH … otherwise reset the lab" (exit 3);
      `devlab reset` recovers in 63 s (snapshot restore needs no SSH; hosts sync and setup run
      after it). The check itself changes no firewall or sshd setting, so it can't lock anything
      out. `ufw limit 22/tcp` (common advice) blocks devlab: the 6th SSH connection within 30 s
      timed out, and **retries keep the block alive** (each attempt refreshes the 30 s window; a
      loop retrying every ~15 s never got in until it stopped for 45 s). README says to use
      `allow` for 22 here, and the check prints an INFO when 22 is `LIMIT`. Host → web1:8080 is
      not used by any 2.11 link (only lb:80), so "8080 only from lb" breaks nothing of devlab's.
    - **2.11 restart mid-lab:** the solved VMs got new addresses; web1/web2's `8080 from <lb's old
      address>` no longer matched: lb's 8080 lines and the balance lines FAIL, INFO "ufw on web1
      allows 8080 from 10.97.0.217, but lb's address is now 10.97.0.33 (… update the rule)"; after
      replacing the rules and reloading nginx: all PASS, twice in a row (web1 3 s, web2 3 s, lb 6 s).
    - **2.11 wrong solutions** (from the solved state, one change, all three checks): settings at
      the end of `sshd_config` (legacy wins) → that VM's sshd line (an INFO per setting naming
      `10-legacy.conf:N`) + running-sshd line; changed but not restarted → running-sshd line only
      ("still offers: publickey,password,keyboard-interactive … restart"); `MaxAuthTries 6` → sshd
      line (INFO names `00-hardening.conf:5`); legacy file deleted and nothing written → sshd line
      (X11 from `sshd_config:99`, MaxAuthTries "sshd's built-in default"); ufw off on web2 → its ufw
      line, web1→web2:8080 line, lb's 9123 line; `default allow incoming` on web1 → its ufw line,
      web2→web1:8080, lb's 9123 line; `allow 8080/tcp` for all on web2 → web1→web2 line; 8080 from
      lb's /24 → web2→web1 line; lb without 80 → "lb answers on 22 and 80" (balance line "not
      checked: lb's port 80 doesn't answer"); web1 without 8080 from lb → lb's web1:8080 line and
      the balance lines (all answers from web2); `ENABLED=no` → ufw line (INFO "won't start at
      boot"); `PermitRootLogin no`, no 22, `limit 22` → see above.
    - **2.12 setup.** db: PostgreSQL + role/db `shop`, `conf.d/50-network.conf` (`'*'`), pg_hba
      `host shop shop web1 scram-sha-256`. web1: shop as in 2.7 but `StartLimitIntervalSec=0`,
      `RestartSec=10` (restarts forever, so it comes back by itself once db does), then 2 products
      added after the seed (a database made again from scratch has 5, not 7). lb: nginx site
      `shop` → `web1:8080`, the products answer through lb saved (SHA-256), then the edit: upstream
      `web1:8008` and `proxy_read_timeout 30s` without `;`, applied with a restart that fails
      (nginx down). web1: drop-in `memory.conf` `MemoryMax=64M` → `Failed with result 'oom-kill'`
      (`Memory cgroup out of memory: Killed process … (java) … anon-rss:64300kB`) about once a
      minute (the JVM needs ~55 s to reach the cap). db: products count + checksum noted, the
      network file removed, restart → `listen_addresses` = `localhost`.
    - **2.12 memory limit: 256 MB is not enough on this VM.** With `MemoryMax=256M` the shop is
      OOM-killed (peak 210 MB, 5 restarts in 90 s); 384M and 512M: ready in 9 s, peak 310 MB (2 GB
      `web1`, the JVM's default heap is 1/4 of RAM). The check keeps the table's "≥ 256 MB or
      none" for the limit line; the 20-second line catches a limit the shop doesn't fit in
      (tested: 256M → ready + stable lines FAIL, limit line PASS). README: "no memory limit, or one
      of at least 256 MB that the shop really fits in (the 20 seconds tell)". Raising the line to
      512 MB was considered and **decided against (owner, 2026-12-10)**: 384 MB works, so 512 would
      fail a limit that works (and a heap cap plus a smaller limit); the OOM INFO added in the
      review (below) explains the failing lines instead.
    - **2.12 check.** web1 waits up to 150 s for readiness, but stops as soon as systemd restarts
      the shop again (changed in the review, see below: now only after an OOM kill) (an OOM loop won't get ready by waiting: 24 s instead of 150 s), then watches
      MainPID/NRestarts/readiness for 20 s; the limit comes from the cgroup (`memory.max`), so a
      drop-in removed without `daemon-reload` still fails. lb compares the products answer with
      the saved one; INFOs tell connect failure, a 10 s timeout ("nginx waits for the app behind
      it") and HTTP codes apart, and name `/etc/hosts` newer than nginx's last load (as in 2.10).
      The check doesn't name the faults (no file names, no values): "sudo nginx -t on lb reports
      an error", "shop.service is active; systemd started it again N time(s)".
    - **2.12 wrong solutions** (from the solved state): only the `;` fixed → lb products line
      (INFO "lb answers HTTP 502"); nginx left stopped → nginx line + products line; `MemoryMax=200M`
      → web1's three lines; `256M` → ready + stable lines; drop-in removed without `daemon-reload`
      (systemd warns, keeps 64M) → web1's three lines; `systemctl set-property shop
      MemoryMax=infinity` with the drop-in still there → all PASS (accepted); `listen_addresses`
      written but only reloaded → db listen line (INFO "needs a restart") and, while the shop waits
      for db, lb "took more than 10 s"; `host all all 0.0.0.0/0 trust` → pg_hba line (three INFOs);
      `listen_addresses = 'localhost, <db ip>'` → all PASS (accepted); database dropped and created
      again (Flyway re-seeds) → data line ("5 rows; before the outage it had 7") + lb products line;
      the 2 products added back by hand → still both lines ("as many rows … but they changed").
      Solved: all PASS twice (db 0.2 s, web1 20 s, lb 0.2 s).
    - **2.12 restart mid-lab** (solved, `multipass restart` of all three, hosts synced): db and web1
      PASS; lb 502 or a 10 s wait (nginx resolved web1 at boot, before devlab's hosts sync, as in
      2.10) with the INFO "devlab updated the addresses in /etc/hosts after nginx last read them …
      reload nginx"; after the reload PASS. README says so.
    - **TUTORIALs as `learner`** (from the starting state, on lb): 2.11 11 blocks in 23 s, all exit 0
      (`sshd -T -f` practice file shows the first value winning, `sshd -t` names the bad option,
      the probe shows `publickey,password,keyboard-interactive`, `ufw --dry-run` prints the
      `-A ufw-user-input … -s 10.11.12.13 -j ACCEPT` line); 2.12 9 blocks in 18 s (the boss lesson
      is a method plus tools on unrelated services: `systemctl status`/`journalctl -u ssh`,
      `ss -tlnp`, a throwaway `systemd-run -p MemoryMax=20M` python that gets
      `failed (Result: oom-kill)` (exit 3 from `systemctl status`, expected), `dmesg`,
      `systemctl cat ssh.socket`, `curl -v` to a closed port, two quizzes).
    - **Follow-ups from PR #39's re-review:** (a) 2.10's own-rule INFO counts only rules with no
      `--dport` or with 8080 (also in a `--dports` list), one per line; tested with `iptables -S`
      lines (port 22 and `--dports 22,80` skipped, `--dports 22,8080` kept). (b) 2.9: a bare
      `current` in `unlinkat`/`renameat*` counts only with `AT_FDCWD`; an absolute
      `/opt/hello/current` with any directory fd. (c) the from-1.0.0 INFO now says "go back to the
      release current pointed to before the switch (not a remembered or computed one)". (d) 2.9
      TUTORIAL line 4 wrapped.
    - Memory, 2.12 solved (lite `lb` and `db`, standard `web1` with the shop): `vmmem` 1026 / 1026
      / 2052 MB, host free 11.79 GB of 31.68; inside lb 281 MB used / 615 available, db 324 / 571,
      web1 590 used (java RSS 322 MB). On a lite `web1` (896 MB) the shop ran in 2.7 already; with
      the JVM's default heap at 1/4 of RAM it uses less there.
    - **Real-VM cycle (`LabCycleVmTest`, start → check FAILS → solve → check PASSES → reset):**
      2.9 127 s, 2.11 194 s, 2.12 376 s (and 671 s on the first run, creating `db`), in one run;
      2.10 failed there after solve: follow-up (a) appended a newline per address, so the "rule of
      your own" text was never empty and the three failure lines said "not checked: your own
      firewall rule" with no rule present. Fixed (empty lines dropped) and re-run: 2.10 252 s,
      PASS. On the real lb after that: a `--dport 22` DROP toward web1 → no INFO; a
      `--dports 22,8080` REJECT → the INFO with its `-D` command and the three "not checked" lines.
    - **Review fixes (2026-12-10; code-reviewer: approve after fixes; security-reviewer: OK to
      merge).** (a) 2.12 web1 check failed a correct fix when db was fixed last (as hint 1's order
      suggests): the shop, restarting every 10 s while db was down, bumped `NRestarts` and the wait
      stopped. Now it stops early only when the shop waits for a restart after an OOM kill
      (`SubState=auto-restart` and `Result=oom-kill`; measured: systemd keeps `oom-kill` during the
      wait and resets it to `success` at the next start) and otherwise waits through restarts. (b)
      2.12 INFO "the kernel killed the shop because it went over its memory limit (N MB)" (the
      `Result` above, or `Failed with result 'oom-kill'` in the journal since the check began);
      the limit line now reads "is not below 256 MB (or there is none)". (c) 2.11 web checks always
      start a new 9123 service (a reused one could stop before lb's check: false PASS of the
      9123 line, which is the only line that catches `ufw allow from <lb>` with no port), 180 s,
      and an INFO when it never listens. (d) Nits: setup-lb/setup-web1 say why they stop; 2.11
      setup puts ufw's default policies back before `ufw --force reset`; the stale-address INFO
      reads the address before a `# comment`; the 2.12 `hungry` TUTORIAL block can run twice;
      2.11 README: no account has a password, don't set one while the legacy settings are active.
      Results (Windows/HCS, lite `lb`/`web2`/`db` created again, the owner's standard `web1`):
      `LabCycleVmTest` 2.11 + 2.12 green in 650 s. 2.12 from the broken state: web1 check stops
      after 13 s with the OOM INFO (64 MB); fixes on lb, web1, then db, Check right away (shop in
      `auto-restart`, `Result=exit-code`) → all PASS (web1 29 s); `MemoryMax=256M` → ready +
      stable FAIL, limit PASS, OOM INFO (256 MB), web1 9 s; solved: all PASS twice. 2.11 solved:
      all PASS; `ufw allow from <lb>` on web2 → lb's 9123 line FAILs ("answers on: web2") on the
      first click and again 100 s later; an 8080 rule from an old address with a comment → the
      stale-address INFO names it. `hungry` block twice as `learner`: both `failed (Result:
      oom-kill)`.
12. **Release v0.2** (release-engineer): version 0.2.0, README, release notes, manual run of 2.6 and
    2.10 on Windows (HCS) and macOS arm64, 2.1 on Ubuntu; security review of the release; tag
    `v0.2.0`. *Done when:* `release.yml` published installers + `SHA256SUMS`, smoke tests green,
    nightly labs-e2e green for both modules.
    *Decided (owner, 2026-12-10):* no macOS, Ubuntu or 8 GB Windows machine is available for v0.2,
    so the manual runs there are not done: macOS and Linux packages are built and smoke-tested in
    CI only, and the release notes say so (as for v0.1). Windows: the packaged app (the `.zip`
    from a manual `release.yml` run; packaging and the MSI are unchanged since v0.1, whose MSI was
    installed by hand) runs 2.6 and 2.10.
    *Status (2026-12-10):* release prep in PR #41: all four packages built and smoke-tested by its
    `release.yml` run (nothing published). Windows by hand (the run's `devlab-0.2.0-windows-x64.zip`,
    own data folder, Windows 11, HCS, Multipass 1.17): `devlab --version` 0.2.0, doctor all OK,
    `list` shows Module 2; **2.6** start 54 s → check 5/6 → solved → 6/6 → reset 29 s → 5/6;
    **2.10** start 92 s ("This lab uses 3 VMs: lb, web1, web2") → 3/9 → solved → 9/9 (failover
    under 3 s) → reset 64 s → 3/9; UI pages (course, 2.10, 2.12, Settings) served after the
    login code, 401 without it. Release security review: OK to tag (one optional hardening, see
    follow-ups). Nightly labs-e2e green for both modules (2026-12-08, 2026-12-09).
    *Follow-ups after v0.2:* `Tutorial.HIDDEN` also rejects U+2028/U+2029 (`\p{Zl}\p{Zp}`, review
    suggestion; display-only, not exploitable); 2.12's web1 check skips the 150 s wait while db's
    port doesn't answer (code review of #40).
    *Released (2026-12-10):* PR #41 merged (744ffc8), annotated tag `v0.2.0` pushed; `release.yml`
    green on all four packages and published the release (not a draft): `.msi`, `.dmg` arm64 and
    x64, `.deb`, the Windows/macOS zips, the Linux tar.gz and `SHA256SUMS`. All 8 files downloaded
    and checked against `SHA256SUMS`; the published Windows zip reports `devlab 0.2.0`.

## Spike results (step 4)

Run 2026-12-08 on the main Windows dev machine (Windows 11 Pro, 32 GB RAM, 12 logical CPUs),
Multipass 1.17.0+win, HCS driver. VMs were created only through devlab: a temporary lab
`labs/02-vms/2.0-spike` (setup scripts that print `SPIKE …` lines, removed again before the
commit) run by the real-VM test with the lite profile:
`./mvnw -B -o -Pvm-tests -pl devlab-core -am test -Dtest=LabCycleVmTest -Ddevlab.it.lab=2.0-spike`.
Run 1 used `lb`, `web1`, `db` (all three cache files, three VMs at once): full cycle green in
483 s, including creating the three VMs. Run 2 used `web2`: green in 253 s. So **all four VMs
launch on lite** with `cloud-init status: done`. Both runs did start → check → solve → check →
**Reset → setup again**, so every probe ran twice: once on new VMs and once after `clean`
was restored. The spike VMs were deleted afterwards (`multipass delete --purge` of those four names).
The cache files were first called `web-cache.yaml` etc.; `devlab lint` reads every `vms/*.yaml`
without `cloud-init` in its name as a VM definition, so they are now `*-cache-cloud-init.yaml`
(same content as in the spike; §7.4 updated).

Guest: Ubuntu 24.04.5 LTS, kernel **6.8.0-147-generic** (the generic kernel, also under HCS); a
lite VM sees `total=896` MB in `free -m` (282 MB used, 614 MB available after boot).

**(a) apt cache in `clean`, installs without the archive: works.**
- Cache after cloud-init (`/var/cache/apt/archives`): `lb` 14 debs / 3.0 MB, `db` 21 debs /
  44 MB, `web1`/`web2` 48 debs / 63 MB (much less than the ~300 MB guessed in D21). Same counts
  after Reset, so the cache is part of `clean`. Versions are from `noble-updates`, e.g. nginx
  1.24.0-2ubuntu7.21, openjdk-21-jre-headless 21.0.13.1, postgresql-16 16.16, restic 0.16.4,
  gunicorn 20.1.0 (`gunicorn` is the command package, it depends on `python3-gunicorn`),
  dnsmasq 2.91. `lvm2` (2.03.16-3ubuntu3.2) is already installed in the cloud image, so
  `--download-only` skips it (it stays in the list as documentation; installing it is a no-op).
- Nothing cleans the cache: no `docker-clean` in the image; `APT::Periodic::AutocleanInterval "0"`.
  `vm-lib/apt.sh` writes `90devlab-keep-debs` (`APT::Keep-Downloaded-Packages` and
  `Binary::apt::…` = true, because the `apt` command deletes downloaded debs by default); the nginx
  deb was still in the cache after a learner-style `apt install -y dnsmasq`.
- With outbound TCP 80/443 rejected (`iptables -I OUTPUT … --dports 80,443 -j REJECT`, same for
  ip6tables, and the archive checked unreachable), times per call, both runs:
  `devlab_apt_install nginx` rc 0, 3.7 s (lb, web1, web2); `postgresql` rc 0, 10.8–11.0 s, cluster
  16/main online; `--no-install-recommends openjdk-21-jre-headless` rc 0, 5.7–6.1 s;
  `python3-flask gunicorn restic lvm2 postgresql-client` rc 0, 5.0–5.3 s; learner-style
  `apt install -y dnsmasq` rc 0, 2.3–2.5 s. A package **not** in the cache (`sl`) fails cleanly
  offline (rc 100 after 16–20 s) and installs through the fallback once the network is back
  (rc 0, ~4 s). `devlab_install_shop` (Java from the cache, jar from GitHub) took ~8 s.
- Note for 2.3: `apt install dnsmasq` succeeds (`ii`) but `dnsmasq.service` is `failed`,
  because systemd-resolved already holds port 53. The lab expects this ("without fighting
  systemd-resolved"); the README/TUTORIAL should say that this failure is what happens first.
- Note for every lab: `unattended-upgrades` and the daily list update stay on
  (`Update-Package-Lists "1"`). In a VM that runs for days the lists can move past the cached
  versions; then `devlab_apt_install` falls back to downloading (tested above).

**(b) LVM snapshot + merge on a loop device: works on HCS.** `dm-snapshot` is not loaded at boot
(`dmsetup targets`: multipath, striped, linear, error); `modprobe dm-snapshot` loads it (adds
snapshot, snapshot-origin, snapshot-merge). Then a 400 MB loop file → `pvcreate`/`vgcreate` →
200 MB LV, ext4, 50 MB random data + a text file → `lvcreate -s -n before-upgrade -L 100M` → data
changed and deleted → `umount` → `lvconvert --merge` (finished at once, origin not open) → `lvs`
shows only `app` → `mount` → checksum identical (`7e3f47a4024de6d1` before and after), text file
back to `original`. 31–34 s, mostly writing random data; passed 4 times (web1 and web2, before
and after Reset). Lab 2.6 setup should `modprobe dm-snapshot` itself instead of relying on
autoloading (not tested). **D20 stands, no btrfs fallback needed on HCS.** The QEMU kernel (CI,
Linux, macOS): see (d).

**(d) QEMU/KVM (CI), 2026-12-08.** The same spike lab on `web2` (lite), in a one-off labs-e2e
run from a throwaway branch (run 47913113678, GitHub `ubuntu-24.04` runner, Multipass 1.17.2,
QEMU/KVM; the branch was deleted afterwards). Same guest kernel 6.8.0-147-generic. Start, check,
solve, Reset, check: passed in 252 s, setup ran twice (new VM and after Reset).
- Cache: 48 debs, 63 MB, identical after Reset; `cloud-init status: done`.
- With outbound 80/443 rejected: nginx 6.1–6.2 s; openjdk-21 11.1–11.3 s; flask, gunicorn,
  restic, lvm2, postgresql-client 7.7–8.1 s (all rc 0). Slower than HCS, CI runners have fewer
  cores.
- `dmsetup targets` before: multipath, striped, linear, error; after `modprobe dm-snapshot`:
  snapshot, snapshot-origin, snapshot-merge added. LVM snapshot + merge restored the data
  (checksums equal) twice, 32 s each. **D20 stands on both kernels.**
- Inside the VM: 955 MB total; 294 MB used idle, 573–581 MB with shop (RSS ~300 MB).

**(c) Memory, three lite VMs + shop.** Sampled every 15 s on the host (`Win32_OperatingSystem`,
`Get-Process vmmem*`):
- HCS reserves each VM's memory up front: one `vmmem` process per VM with **1026 MB private
  memory per lite VM** (the user's 2 GB `standard` VM showed 2052 MB). With `lb`, `web1`, `db`
  running: **3078 MB private**; the working set rose to 3064–3068 MB once shop ran.
- Host free memory: ~13.05 GB with no VM running, ~9.45 GB with the three VMs + shop, so
  **about 3.6 GB** for three lite VMs, including Multipass overhead.
- Inside `web1` with shop (`java -jar`, RSS ~300 MB): `used=572–582`, `avail=313–324` MB of 896.
  `lb` with nginx + dnsmasq: 320 MB used; `db` with PostgreSQL: 334–361 MB used. No OOM, no swap.
- This host has 32 GB, so the "8 GB Windows host" case was **not run on real 8 GB hardware**.
  From these numbers, an 8 GB host keeps ~4.4 GB for Windows, the browser and devlab with a 3-VM
  lab, a little less than the ~5 GB estimated above. **D19 (a) stays.** A 2.10 run by hand on an
  8 GB Windows machine is part of step 12.

## Tests
**Engine (fakes, step 2)**
- E1: check on `[web1, lb]` where `lb`'s upload or exec throws `SshException` → report has web1's
  items, one FAIL item naming `lb` and "locked out / Reset", `passed=false`, exit code ≠ 0,
  progress records a failed check; an `SshException` on the only VM → one FAIL item, no exception.
  A timeout still gives the existing timeout message (no regression).
- E2: lab with 3 VMs, profile lite (1 GB each) → first log line "This lab uses 3 VMs: lb, web1, web2
  (about 3 GB of memory)"; mixed sizes add up; creating the 2nd of 3 VMs logs "(VM 2 of 3)".
- Setup list with the same VM twice (2.12: db, web1, lb, db) runs in exactly that order, and files
  are uploaded once per VM; same script file on two VMs (2.10) uploads to both.
- Validator: same script name on two different VMs accepted; twice on the same VM rejected
  (existing rule, add the test if missing).
- E3: `devlab.it.module=2` selects only `2.*` labs; `devlab.it.lab=2.1-a,2.3-b` selects both;
  unknown ids / empty module → skipped, not an error.

**Content (steps 4–11)**
- `LabCycleVmTest` over every Module 2 lab (lite profile), plus the per-lab edge cases built into
  the checks: 2.1 page served only from the home dir fails; 2.2 shop still on 0.0.0.0:8080 fails;
  2.3 `nope.lab.internal` forwarded upstream fails; 2.5 a script that works only with a login
  shell's PATH fails under `env -i`; 2.6 restoring files by copy (snapshot never taken) fails;
  2.8 a full `pg_restore --clean` (loses the 2 new products) fails; 2.9 a deploy that copies the
  directory instead of switching the symlink fails; 2.10 the default `proxy_connect_timeout` fails
  the DROP phase; 2.11 a later drop-in that loses to `10-legacy.conf` fails; 2.12 fixing two of
  three faults fails.
- Each solve script is the minimal correct answer, so a passing check proves the check accepts a
  normal solution.
- Check idempotence: run check twice after solve → PASS both times.
- E1 by hand: in 2.11 deny port 22 on web1 → Check shows the lock-out FAIL item, Reset recovers.

## Decisions (approved)

Decided 2026-12-07 as recommended (project.md §17).

| # | Topic | Options and trade-offs | Recommendation |
|---|---|---|---|
| D19 | Module 2 VM sizes and limits | (a) all four VMs follow Settings (`standard` 2 GB / `lite` 1 GB); labs use at most 3 VMs; worst case 3 GB on lite, 6 GB on standard. Simplest, no new profile. (b) `lb` and `web2` fixed at 1 CPU / 1 GB even on standard: 3-VM labs need 4 GB on standard; one more special case. (c) a new `small` profile (512 MB) for `lb`/`web2`: 2 GB on lite, but apt and cloud-init get slow and fragile at 512 MB. | **(a)**. Revisit (b) only if the 8 GB Windows test in step 4 shows memory pressure. |
| D20 | Lab 2.6 "snapshot & restore" without the learner touching Multipass | (a) **In-VM LVM snapshot** of a loop-backed volume, rolled back with `lvconvert --merge`: real server skill (Ubuntu Server installs use LVM), fully checkable, no engine change; the TUTORIAL explains that provider snapshots (and devlab's own Reset) are the same idea one level down. Needs `dm-snapshot` in the VM kernel (spike in step 4). (b) **devlab UI "Snapshot / Restore" buttons** through `VmProvider` with learner-named snapshots: closest to a cloud console, but new endpoints + security review, must protect `clean`, unavailable on drivers without snapshots, and teaches a click rather than a skill; the check would need engine state. (c) btrfs subvolume snapshots: simpler commands, but rare on Ubuntu servers. | **(a)**, title "Snapshot before a risky change". Keep (b) as a possible later UI feature, not a lab. Fall back to (c) if the spike finds no `dm-snapshot`. |
| D21 | Packages the labs need | (a) install at lab time from the archive, as Module 1 does: simplest, but every Start/Reset re-downloads (Java ~200 MB, PostgreSQL ~50 MB) and CI pays it twice per lab. (b) **per-VM cloud-init pre-downloads** them into the apt cache (part of `clean`); installs stay a learner/setup step, fast and archive-independent; `devlab_apt_install` falls back to a normal download if the cache is stale. Costs ~300 MB disk per VM and ~1 min on first creation. (c) pre-install in cloud-init: fastest, but "install nginx/PostgreSQL" disappears from 2.1/2.7. | **(b)**. |
| D22 | py-hello and go-hello for 2.4 / 2.9 / 2.10 | (a) **`apps-v0.2.0` release**: `py-hello.tar.gz` (our source) + go-hello with an optional `HOST` env so it can listen on 127.0.0.1 only; Flask + gunicorn from Ubuntu apt (no PyPI in VMs). One source of truth, pinned + SHA-256 like D4. (b) copy `app.py` into each lab's `files/` and accept go-hello on all interfaces: no release, but duplicated source and 2.4 can't require loopback-only. (c) as (a) but pip + venv from PyPI: matches `requirements.txt` exactly, adds a network dependency and slower setup; venv is better taught in Module 3. | **(a)**. |
| D23 | labs-e2e with 21 labs | (a) one job, all labs: ~85–100 min, close to the 120 min limit, disk too small for 6 VMs. (b) **matrix by module** (parallel jobs) + PRs run only the modules they touch + disk cleanup; split Module 2 in two halves later if it passes 60 min. (c) one job per lab: fastest wall clock, but each job pays Multipass install, image download and VM creation (~5 min × 21) and floods the queue. | **(b)**. |
| D24 | Root login in 2.11 (devlab runs setup/check as root over SSH, §7.3) | (a) **keep root key-only**: learners set `PermitRootLogin prohibit-password`; README explains that on a real server you'd turn root off, and why devlab can't here; E1 turns a lock-out into a clear FAIL. No engine change. (b) devlab runs setup/check as `learner` + `sudo`, so learners can set `PermitRootLogin no`: best practice, but changes the security model and every lab's execution path (big change, security review). (c) (a) now, (b) as a Module 8 (8.2) prerequisite. | **(c)**: (a) for v0.2; decide (b) when planning Module 8. |

Smaller choices made in this plan (approve with it): DNS suffix `lab.internal`; values shared
across VMs are fixed lab constants (2.7 password), not an engine-provided seed; a check may
change state only if it restores it in a `trap`.

## Risks / open questions
- **3 VMs on 8 GB Windows hosts** (HCS reserves memory): measured in step 4 on a 32 GB host
  (~3.6 GB for three lite VMs + shop, see the spike results); the real 8 GB run is not done for
  v0.2 (no such machine, see step 12); fallback D19 (b) if users report memory pressure.
- **LVM snapshot support** in the VM kernels: works on HCS and QEMU/KVM (step 4 spike);
  fallback D20 (c).
- **IP changes after a host reboot**: 2.3 (resolved `DNS=` and dnsmasq's cached `/etc/hosts`) and
  2.11 (`ufw … from <lb ip>`) hold IPs, which are inherent to DNS servers and firewall rules. On
  resume the hosts block is re-synced but those configs may be stale. READMEs say: after a
  computer restart, update the IP or click Reset. (A `SIGHUP` to dnsmasq after the hosts sync would
  be an engine special case; not proposed.)
- **2.8 `pg_restore` details on PostgreSQL 16** (which TOC entries carry the identity sequence and
  constraints): the lab-author verifies before fixing the check's exact requirements.
- **2.10 timing**: done in step 10: `curl -m 4` per DROP request, check timeout 240 s; the check
  waits until web1 is used again between REJECT and DROP and in its trap, so `max_fails` state
  doesn't leak into the next run.
- **2.10 after a computer restart**: nginx on lb resolves `web1`/`web2` from `/etc/hosts` when it
  starts (at boot, before devlab's hosts sync), so after new addresses the lab fails until
  `systemctl reload nginx`. README + an INFO line say so. Possible engine follow-up (not now): a
  per-lab "after hosts sync" hook, or reloading nginx on lb after the sync.
- **CI disk and time** on hosted runners: measured in step 3/4; self-hosted stays the D17 fallback.
- **First start of a 3-VM lab** creates VMs one after another (~3 min each on Windows). Most labs
  add at most one new VM (2.1 web1, 2.3 lb, 2.7 db, 2.10 web2), so the cost is spread out. Parallel
  creation is not proposed (more complex job logging, more memory pressure at once).
