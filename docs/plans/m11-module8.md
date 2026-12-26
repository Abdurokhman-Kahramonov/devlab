# Plan: M11 — Module 8 "Security" → v0.7

**Done (2026-12-23):** v0.7.0 released, after the owner's yes. Open for later: the last points of the security review in step 10.

Status: **approved by the owner (2026-12-17)**: "yes I approve, go ahead", with the three recommended
answers: D64 keep root login by key, D65 slower Starts with a hint on older `ci` VMs, and HTTPS/TLS left to
the Capstone (eight labs). D58–D66 are in project.md §17.

## Goal
Learners look at the systems they built in earlier modules the way an attacker would, and close what
they find: a private network for the database, a smaller attack surface, the OWASP Top 10 on a
deliberately broken shop (OWASP Juice Shop), the same kind of bug found and fixed in our own shop,
scans in the pipeline, leaked secrets found and rotated, secrets kept encrypted in git, and finally a
security audit of the Module 2 setup. Eight labs, released as **v0.7**. (Module 6, the cloud, still
comes later, §14.)

Every lab says it plainly: **attack only your own lab machines.** Doing the same to someone else's
system without permission is a crime in most countries.

**Done when:**
- every Module 8 lab (8.1–8.8) passes the real-VM cycle `start → check FAIL → solve → check PASS →
  reset → check FAIL` in the `labs-e2e` Module 8 job(s), and locally (Windows/HCS); Modules 1–5 and 7
  stay green;
- `devlab lint` and shellcheck are green;
- every lab has `TUTORIAL.md`, `README.md`, 3 hints and `solution/`; every `run` command of every
  tutorial has been run on a real VM as `learner`;
- every lab was tried by `tester` and every PR was read by `code-reviewer` before its merge;
  `security-reviewer` has seen the `sec` VM, the tool downloads, Juice Shop's isolation and every lab
  that runs an attack tool or a vulnerable program;
- no command in a Module 8 tutorial, README, solution or check targets anything but the lab VMs (D63);
- v0.7.0 is published, and 8.3 and 8.8 were done by hand with the packaged app on Windows. macOS/Linux
  as in D25.

## What earlier modules already teach (and what this module does with it)
| Outline item (§13) | Already taught | Here |
|---|---|---|
| 8.1 DB reachable only from web VMs | 2.7: `pg_hba` only from web1, SCRAM. 2.11: ufw default deny, a port only from lb | **Deepened**: a real private network with WireGuard; PostgreSQL listens only there; the proof is on the wire |
| 8.2 fail2ban + SSH hardening, nmap | 2.11: every sshd setting, ufw | **SSH hardening dropped** (2.11 has it; the boss checks it again). Kept and deepened: the outside view with nmap, closing services at the source, fail2ban |
| 8.3 OWASP with Juice Shop | nothing | **New** |
| 8.4 same bug class in shop | nothing | **New**; also teaches password rotation after a leak |
| 8.5 Trivy in CI | 5.1–5.4: pipelines, registry | **New**: a scan gate before the push |
| 8.6 secrets path hardcoded → env → K8s Secret → CI secret → SOPS | 3.3/3.4: `.env`, 4.5: K8s Secret, 5.2: CI secret | **Merged**: the first four steps become a short recap in 8.7's tutorial; the lab itself is SOPS + age |
| 8.7 gitleaks on history | nothing | **New**, moved to 8.6, with rotation and a gate on pull requests |
| 8.8 (B) audit of Module 2 | 2.12 is break-fix, not security | **New** |

## Decisions

**D58 — Where it runs.** Three places, each reused where it already has what the lab needs:
- Module 2's `lb`, `web1`, `db` (size from Settings, at most three per lab as D19) for 8.1, 8.2, 8.8;
- `ci` of Module 5 (4 GB, Gitea, runner, Docker, a one-node cluster) for 8.5, 8.6, 8.7;
- one new VM **`sec`**, fixed 2 CPU / 2 GB / 20 GB on both profiles (as `docker`, D26), for 8.3 and 8.4:
  Docker Engine (D27), Juice Shop, nginx with the guard (D51), PostgreSQL, Java 21 JDK and Maven with
  the shop's dependencies already downloaded.
Worst case on an 8 GB computer: 4 GB (`ci`), as in Module 5. *Instead:* (a) Juice Shop and the shop build on
the `docker` VM: no new VM, but `docker`'s `clean` of existing installs lacks the image, so every Start and
Reset would download it again, and Module 3's reset helper checks an exact image list; (b) all on Module 2's
VMs: on the lite profile (1 GB) Juice Shop and a Maven build don't fit.

**D59 — Juice Shop.** OWASP Juice Shop (MIT licence), the official image `bkimminich/juice-shop`
pinned by index digest (amd64 + arm64), pulled once at VM creation, so it is part of `clean`. Run as a
container on its own internal Docker network at a fixed address (10.250.250.2), published on no port of the
VM; nginx with `devlab_guard` (D51) on port 3000 shows it on the VM's address. The container has **no way
out**: the internal network has no route beyond itself, and two firewall drops (INPUT and `DOCKER-USER`,
set by a unit that runs before Docker, checked at every start) stop it from starting a connection to the
VM or past it, so its SSRF challenges can't reach the internet, the computer or other lab VMs (the spike's
choice: all three). The guard also refuses reads, writes and WebSockets from other websites (wrong
`Origin`, or a cross-site request that isn't a navigation); their plain GETs still reach it (accepted,
owner 2026-12-17). It runs in CTF mode with a random key per setup, so each solved challenge shows a flag
that only this VM's key can make. Attack traffic only goes from the learner's browser or terminal to
`sec`. *Instead:* the packaged Node.js release is x64 only (no Apple Silicon); building from source runs
`npm install` with ~1 GB of downloads at every VM creation.

**D60 — How the tools get in.** From the Ubuntu archive with apt (D21 cache for new VMs): `nmap`,
`fail2ban`, `wireguard-tools`, `age`, `openjdk-21-jdk-headless`, `maven`. From the makers' GitHub
releases, pinned by SHA-256 in `vm-lib/sectools.sh` (D49 style): **Trivy**, **gitleaks**, **SOPS**. Trivy needs
extra care: its own release process was attacked in March 2026 (malicious v0.69.4 and Docker Hub
images 0.69.5/0.69.6, GHSA-69fq-xp46-6x23). So the pin is a version not named in that advisory, its
checksum file and cosign signature are checked by hand in the bump PR, and devlab never uses
`trivy-action`, `setup-trivy` or the `aquasec/trivy` image. Nothing is downloaded on the computer itself.
*Instead:* each tool as a Docker image: more Docker Hub pulls, and exactly the path the attack used.

**D61 — Trivy's vulnerability database.** Pinned by the SHA-256 of its layer (`db.tar.gz`, the OCI artifact
`ghcr.io/aquasecurity/trivy-db:2`), with each source's own manifest digest for that build: ghcr.io, then
`mirror.gcr.io/aquasec/trivy-db` (Trivy's maker pushes the same layer to each registry with `oras push`, which
gives each its own manifest; step 3). Downloaded once at VM creation into `clean` (155 MB; 2.0 GB unpacked,
shared read-only by root, `learner` and the runner; only `trivy.db` and `metadata.json` are taken from the archive, as regular files, at most 8 GiB), and every scan in the labs runs offline (`--skip-db-update
--offline-scan`; `TRIVY_SKIP_DB_UPDATE=true` for logins and the runner, so a plain `trivy image` stays on it
too). So a finding today is the same finding in a month, for the learner and for the nightly CI run. It is
bumped by PR together with the pinned images and Go, at each module release. Only if every source answers
the pinned manifest with HTTP 404 or `MANIFEST_UNKNOWN` (risk 4; any other failure, such as no answer, a crawl,
429 or 5xx, takes nothing, and 8.5–8.7's Start tries the pinned build again), the newest build (tag `2`) of
the same sources is taken, refused if its `org.opencontainers.image.created` is missing or older than the
pinned build (no rollback; Trivy's maker's workflow always writes it), checked for its media type and its
single layer, logged loudly and stamped "unpinned" with the day; it stays frozen in
`clean` (`devlab_trivy_db_state` tells setups and checks), and the self-test then only asks that the planted
image has findings. No Java database: Trivy would download 1.5 GB of it at the first jar it meets;
`TRIVY_SKIP_JAVA_DB_UPDATE=true` makes such a scan stop with Trivy's own message instead, and Module 8's
scan labs use images without Java. The data comes from many advisories with their own terms;
devlab downloads it from its maker inside the VM and never redistributes it (§4). Checks never count CVEs:
they use a planted old base image whose old, well-known findings stay in every later database, and compare
with their own scan on the same database. *Instead:* the database of the day at each Start: 155 MB per
Start, and the nightly run turns red whenever a new CVE appears in a pinned image.

**D62 — A vulnerable shop, only inside 8.4's VM.** No vulnerable code in `apps/shop` and no new release.
8.4's `files/` holds a small patch (a search endpoint that builds SQL from text, and an `application`
setting that shows Actuator's `env` and `heapdump`); setup applies it to the pinned `shop-src.tar.gz`
(`apps-v0.6.0`) inside `sec` and builds it there, offline. The normal `shop.jar` of every other lab never
contains it. *Instead:* (a) a Maven profile that builds `shop-vuln.jar` into the apps release: CI-tested, but
the vulnerable code lives in the real shop's source and its release, and code scanners flag the repository;
(b) a separate small vulnerable app: clean, but one more app, and the outline says "in shop".

**D63 — Safety: scope of every attack.** Targets are only lab VM names (`web1`, `db`, `sec`, …). Juice Shop
has no outbound traffic (D59). Attack tools exist only inside VMs (nmap from Ubuntu; no brute-force tools,
no sqlmap: SQL injection is done by hand with `curl`). The check's own "attacks" (failed SSH logins,
injection payloads, scans) go only from one lab VM to another and are taken back in a `trap` (bans lifted).
Every Module 8 README and TUTORIAL starts with the "only your own lab" sentence. `security-reviewer`
confirms the targets in every lab PR, and `tester` greps the lab's files for scan and request targets.
*Instead:* a technical block of all outbound traffic from lab VMs: breaks `apt`, Gitea's registry and the
tutorials; a learner with `sudo` could lift it anyway.
*Stale names (PR #94 review):* devlab writes `/etc/hosts` at Start, not at Check, so after a VM or
computer restart a name can point at an old address that DHCP may give to another machine. Every Module 8
script that sends traffic to another VM by name first resolves it once with `devlab_peer_ip`
(`vm-lib/peer.sh`): the address must be on a network of this VM (no gateway hop), not the gateway, and
answer on port 22; then that one address is used for everything (scan, SSH, curl, `/dev/tcp`, route, UDP).
Otherwise the check fails one line with an INFO that names **Start machines** (on VMs already running for
the lab it takes the resume path, which syncs `/etc/hosts` and resets nothing) and sends nothing more
(tested: three SYNs to port 22 of the old address, then nothing). When the address is a neighbour but
port 22 doesn't answer, the INFO says a firewall may block SSH from that VM (the check needs it) or the
addresses are new; the READMEs and hints say 22 stays open from the other lab VMs. Only `/etc/hosts`
counts (`getent -s files`). Remaining gap: another VM on the same virtual switch (a lab VM or the
learner's own non-devlab VM) that now has the old address and answers on port 22 passes this test; the
engine change "sync hosts at every Check" (proposed separately) would close it.

**D64 — D24, root login: defer.** *Decided by the owner (2026-12-17):* **keep root login by key only**
(`prohibit-password`), as today; Module 8's READMEs and the audit boss name it as the one accepted exception
and say why; re-open before v1.0. *Instead:* (b) devlab logs in as its own user
`devlab` with a key and passwordless `sudo`, root login off: the lessons can say `PermitRootLogin no`
without an exception, but `RemoteExec`, setup/check and every VM's base cloud-init change, every existing VM
must be recreated, and a learner who breaks `sudoers` locks devlab out just as before; about the same
security in the VM. (c) devlab uses `learner` + `sudo`: mixes devlab's actions with the learner's account,
which the learner can change. (b) is a big change for little gain inside a throwaway VM, and it doesn't
belong in a content milestone.

**D65 — Existing `ci` VMs.** 8.5–8.7 need Trivy, its database, gitleaks, SOPS and age on `ci`. New `ci`
VMs get them in `ci-cloud-init.yaml`. A `ci` VM made by 0.5/0.6 doesn't have them in `clean`, so its setup
downloads the pinned files (~0.3 GB, measured in step 3) at every Start and Reset and the log says: "This ci VM was made by an
older devlab; delete it once (Settings → delete all devlab VMs) to make Start fast." The same for the apt
packages on Module 2's VMs (small). Every bump of D61's database or of the tools makes existing `ci` VMs
"older" in the same way (~0.3 GB at each Start and Reset of 8.5–8.7 until the VM is deleted): accepted. If
the downloads fail in `ci`'s first boot, the boot still succeeds (Module 5 doesn't need them) and says so
in its log; 8.5–8.7's setups (`devlab_sectools_ci`, after `devlab_ci_reset`) download what is missing and
fail if they can't. *Decided by the owner (2026-12-17).* *Instead:* a `revision` in `vms/*.yaml` that makes Start recreate an
older VM: fixes this for good (and D51's leftover), but it is an engine change and deletes a VM without
asking.

**D66 — How Module 8 checks prove it.** By result, as D48/D56: the check attacks from another lab VM (scan,
connect, injection payloads, failed logins) and expects to fail; it uses its own commits and pull requests
on `ci`; it compares with random values that setup made (ports, tokens, flags, passwords), so answers
can't be copied from another computer; it restarts the services it tests, so a fix that lives only in
memory fails; and it takes back everything it changed in a `trap`, keeping the state on disk until it is
back (as 5.x). Text of a file is read only for "this secret is not written here".

## The VM `sec` (new)
| Part | Pin | Download (amd64, estimate) |
|---|---|---|
| Docker Engine | D27's pins (`vm-lib/docker.sh`) | 94 MB |
| Juice Shop | v20.5.0 image by index digest (Docker Hub, then mirror.gcr.io: D67) | 119 MB (measured) |
| nginx, PostgreSQL 16, Java 21 JDK, Maven | Ubuntu's archive | ~200 MB |
| shop source | `shop-src.tar.gz` of `apps-v0.6.0`, SHA-256 | <1 MB |
| shop's Maven dependencies | downloaded once by a build in cloud-init (Maven Central) | ~130 MB |

About 0.6 GB once. On `ci` (D65): Trivy, its database, gitleaks, SOPS, `age`, and two pinned old base
images for 8.5 (~0.3 GB to download; the database is 2 GB on disk; step 3). On `lb`/`web1`/`db`: `nmap`, `fail2ban`, `wireguard-tools` in their apt cache; on the web VMs also `redis-server` (8.2, step 4).

## Labs (refined §13 table)

| ID | Level / min | VMs, needs | Start state | Task | Check verifies |
|---|---|---|---|---|---|
| 8.1-private-network | hard / 50 | `db`, `web1`, `lb`; 2.7, 2.11 | shop on web1 uses PostgreSQL on db over the shared network (TLS with Ubuntu's self-signed certificate, which the shop doesn't check); PostgreSQL listens everywhere, `pg_hba` allows the whole subnet; no firewall on db. "The provider has no private network." | WireGuard tunnel db ↔ web1 as the README's plan says (`wg0`, db 10.99.0.1, web1 10.99.0.2, db listens on UDP 51820; keys made on each machine, private key root-only, starts at boot); PostgreSQL listens only on localhost and the tunnel and starts after `wg-quick@wg0`; `pg_hba` only web1's tunnel address; shop uses the tunnel; ufw on db: 22, WireGuard's port only from web1, 5432 only on `wg0` | Checks on db, web1, lb, db (step 4). wg0 up as planned and enabled on both; every file holding the private key in use root-only; a handshake in the last 2 minutes on web1 (peer at db's address) and on db (peer at web1's address), which proves each side has the other's public key; PostgreSQL listens on no other address, and `postgresql@16-main` comes after `wg-quick@wg0` (`list-dependencies --after`, or `ip_nonlocal_bind`); `pg_hba` has no other network rule for shop and refuses a login from 10.99.0.1; from web1, db's normal address doesn't answer on 5432; from lb, 5432 doesn't answer on db's address nor on 10.99.0.1 sent through db (a route on lb, taken back); lb's packets to UDP 51820 don't get past db's firewall (an nftables counter at the highest input priority, behind every firewall chain); the shop's connections go to 10.99.0.1 and PostgreSQL sees them from 10.99.0.2; a capture on web1's normal card while the shop restarts has WireGuard packets and no new TCP 5432 connection; all after the check restarts WireGuard and PostgreSQL together (as a boot does) and WireGuard and shop |
| 8.2-attack-surface | medium / 45 | `lb`, `web1`; 1.8, 2.11 | web1 serves go-hello on 8080 for lb, plus leftovers on four random ports, each on every address: Redis without password (`redis-server`), a staging copy of the shop with every Actuator endpoint and a Java debug port (one JVM, two ports), a `python3 -m http.server` over a backup folder; no fail2ban; nmap on lb | From lb, scan web1 with nmap (all ports, versions); write each unexpected port and its program to `~/answers/ports.txt` on web1; close each **at the source** (stop + disable, or bind to 127.0.0.1); fail2ban for sshd: **at most 3 tries within 10 minutes, ban at least 1 hour**, devlab's own address in `ignoreip` (Ubuntu's default jail already has 5 tries, 10 minutes, a 10-minute ban, so those numbers would pass as soon as fail2ban is installed; step 4) | Checks on web1, lb, web1 (step 4). Answers equal setup's random ports and programs (keywords per program); `ss` on web1 shows no planted program or port on a non-loopback address, after the check restarts the running units and starts for a moment the stopped ones that are enabled; go-hello answers; after a restart of fail2ban: active and enabled, the sshd jail on, `findtime` ≥ 10 minutes, `ignoreip` covers the address the check's own SSH session came from; the check's own nmap from lb (all TCP ports) finds exactly 22 and 8080; 3 failed SSH logins from lb get lb blocked within 30 s; lb's ban, read from the ban itself, lasts ≥ 1 hour; then it is lifted |
| 8.3-juice-shop | medium / 60 | `sec`; 2.2 | Juice Shop on sec's address (guard, no way out, CTF key per setup) | Solve five challenges, one per OWASP Top 10:2025 category: Injection (log in as the admin), Broken Access Control (another user's basket), Security Misconfiguration (a confidential document), Authentication Failures (the admin's weak password), Mishandling of Exceptional Conditions (an error page that tells too much); paste each flag and its category into `~/answers/flags.txt` | Each flag equals the HMAC of this setup's key and the challenge (a flag from another VM or an invented one fails, line by line); each category right; Juice Shop still runs; nothing depends on Juice Shop's progress in memory, so a restart of the container changes nothing |
| 8.4-fix-shop | hard / 60 | `sec`; 8.3, 3.5 | shop built from the patched source (D62) runs behind nginx with PostgreSQL; its search builds SQL from text, Actuator shows `env` and `heapdump`, errors show stack traces; a secret table `staff_notes` holds a random token | Prove the injection (read the token with `curl`), fix the code with a bound parameter, rebuild from `~/shop-src`, redeploy; show only `health` and `prometheus`, no stack traces; the heap dump leaked the DB password: rotate it | Token right; the check's payloads (UNION, boolean, comment, URL-encoded; through nginx and on 127.0.0.1:8080) return no hidden row and no 500; normal searches still work, also for a name with an apostrophe (so stripping quotes fails); only `health` and `prometheus` under `/actuator`; an error has no stack trace; the running jar was built from `~/shop-src` (setup's build token, as 3.5); the leaked password is refused by PostgreSQL and the shop works with the new one; all again after the check restarts shop and nginx |
| 8.5-trivy-gate | medium / 40 | `ci`; 5.2 | `acme/hello`'s pipeline builds and pushes on `main`; someone changed the Dockerfile to an old base image "for a shell"; Trivy and its database are on the VM | A job step that scans the built image with Trivy (offline database) **before** the push and fails on HIGH or CRITICAL findings that have a fix; fix the image | Newest `main` run green and its image in the registry; the check's own scan of that image (same database) has no HIGH/CRITICAL with a fix; the check pushes a commit with the old base: red and **no** image for it (so `--exit-code 0`, an ignore file for the finding, or a scan after the push fail); the check's clean commit is green |
| 8.6-leaked-secrets | medium / 45 | `ci`; 5.2 | `acme/hello`'s history holds a Gitea token and a password of the user `deployer` (both "removed" in later commits) and one known fake key in a test | Scan the whole history with gitleaks; list each finding (commit, file, rule) in `~/answers/leaks.txt`; **rotate** both real secrets; ignore only the known fake (by its fingerprint); a `secrets` job that runs gitleaks on every pull request, required before merging | Answers match setup's leaks; the old token and the old password are refused by Gitea's API; the check's pull request with a new realistic secret is red and can't be merged, also when a later commit of that pull request removes it again; one with a different fake key of the same kind is red too (so the ignore is not by rule or path); a clean one is green |
| 8.7-sops-age | hard / 50 | `ci`; 4.5, 5.4 | The registry is private now; the cluster's pull secret was made by hand by "the old admin"; its value is in `~/secrets/registry.env`; nothing about it in git | An age key for CI; `.sops.yaml` for two recipients (CI and the teammate whose public key is in the repository); the Secret encrypted with SOPS (only `data`/`stringData`) in the repository; the CI key as the secret `SOPS_AGE_KEY`; the deploy job decrypts and applies it | The file is SOPS-encrypted for both public keys, values are `ENC[…]`; the plaintext value and any `AGE-SECRET-KEY-` are in no commit of any branch and no run log; the cluster's Secret holds the value and a new pod pulls the private image; the check commits a newly encrypted value: it reaches the cluster through the pipeline within 3 minutes (so applying by hand fails); the teammate's private key (held by the check) can decrypt the file |
| 8.8-security-audit (B) | boss / 75 | `lb`, `web1`, `db`; 8.1, 8.2, 2.12 | The Module 2 shop (lb → web1 → db), with six weaknesses and some things that only look dangerous | Audit the three machines, fix what is wrong with short restarts at most (there is one web server), write `~/audit.md`: each finding, its risk, the fix | Each weakness gone by its result: PostgreSQL reachable only from web1; a stranger's key gone from root's `authorized_keys` on web1 (devlab's stays); `shop.env` and its old backup not readable by others; `/actuator/env` and `heapdump` not reachable through lb; a root cron job no longer runs a file everybody can write; sshd on lb back to key-only (2.11). Products through lb, data intact; the decoys untouched (an exporter on 127.0.0.1, devlab's root key login (D64), `learner`'s sudo, public keys); `audit.md` names every finding (checked only for "not empty", as 7.7) |

**How the harder checks hold** (restarts, wrong solutions):
- **8.1:** checks run on db, web1, lb, then db again (`check-db-net.sh` reads the packet counter that `check-db.sh`
  set and removes it). A port-forward over SSH instead of WireGuard fails the handshake line; ufw "only from
  web1" with PostgreSQL still on db's normal address fails the listen line; a tunnel that doesn't start at
  boot fails after the check's restart. After a computer restart the VMs get new addresses: web1's
  `Endpoint` (by name) is out of date until `wg-quick@wg0` restarts (the check restarts it), and a ufw rule
  with web1's old address no longer matches; the check says so in an INFO, as 2.11 does for ufw.
  lb's line "WireGuard packets from lb don't get in" also needs proof that lb's part reached db (the
  counter counts lb's connection to db's port 22), so a check whose lb part stopped at a stale address
  can't pass it. web1 with a tunnel stops waiting for the shop after 30 s without a handshake (one ping through the tunnel first, since without `PersistentKeepalive` WireGuard only shakes hands when something is sent). The handshake window is
  2 minutes on both sides.
- **8.2:** check order is web1, lb, web1 (changed in step 4): web1 first restarts the leftovers, so lb's scan
  sees what they do after a restart, and lifts a ban of lb left by an interrupted check, so lb's test starts
  clean; lb scans and makes the failed logins; web1 reads lb's ban and lifts it. Blocking a port only with
  ufw fails the `ss` line. The ban test uses unknown user names, which fail2ban's normal sshd filter
  matches (spike). After its restart of fail2ban, web1 waits until the jail's count of failed logins is
  still for 3 s (it has read the journal) before it lifts lb's ban, so a ban for an earlier check's
  logins can't land after the unban (not reproduced with `findtime = 1h` and two or three clicks in a
  row, even without the wait; kept for ~3 s as insurance, also against a ban restored from fail2ban's
  database after an interrupted check). When `ignoreip` names no address in the network devlab connects
  from, an INFO says so (devlab's address may be new after a computer restart).
- **8.3:** if the spike finds that the CTF flags are not what D59 expects, fallback: setup starts a small
  recorder that saves Juice Shop's solved challenges to `/var/lib/devlab/` every 10 s, so a restart loses
  nothing.
- **8.4:** setup builds the vulnerable jar from the patch (offline, ~90 s); 8.4's setup timeout 600 s. Payloads
  are sent with and without nginx, so a WAF-like `location` rule in nginx alone fails.
- **8.5–8.7:** as D48: the check's commits and pull requests are removed in a `trap`, and the state to bring
  back stays on disk until it is back.
- **8.8:** six weaknesses, each in another place, each found with a tool from this module or Module 2. The check
  restarts PostgreSQL, sshd on lb, nginx and shop before it tests, and runs nmap from lb.

## CI
A Module 8 job appears in `labs-e2e` by itself. Estimate: creating `lb`, `web1`, `db` ~5 min, `sec` ~3 min,
`ci` ~5 min, the eight labs 40–45 min: **55–60 min**, and ~27 GB of VM disk with ~39 GB free after the
cleanup step. Measured in steps 2–4. If the job passes 60 minutes or the disk gets short, it is split in two
(D42): `8a` with Module 2's VMs (8.1, 8.2, 8.8) and `8b` with `sec` and `ci` (8.3–8.7), through a part list in
`labs-e2e-modules.py` (a small PR for `release-engineer`). New owned files (`vms/sec*.yaml`, `vm-lib/sec.sh`) go
into `OWNED` with module 8; `ci`'s files get module 8 next to 5.

## Files
- create: `labs/08-security/8.1-private-network/` … `8.8-security-audit/`
- create: `vms/sec.yaml`, `vms/sec-cloud-init.yaml`, `vm-lib/sec.sh` (Juice Shop, the shop's source and
  offline build, check helpers; step 2)
- create: `vm-lib/sectools.sh` (tool pins, Trivy database; step 3)
- change: `vms/ci-cloud-init.yaml` (tools, D65), `vms/lb-cache-cloud-init.yaml`, `vms/web-cache-cloud-init.yaml`,
  `vms/db-cache-cloud-init.yaml` (apt cache)
- change: `vm-lib/guard.sh` (the name `sec`, an address behind the guard; step 2), `vm-lib/apps.sh` (a release
  for `devlab_apps_extract`; step 2)
- change: `labs/course.yaml` (module 8, in step 4), `.github/scripts/labs-e2e-modules.py` (owners; the split if
  needed), `README.md`, `project.md` (§2, §7.3/§7.4, §13, §14, §17)

## Steps (one PR each, in order)
1. **project.md**: D58–D66 as the owner decided them, the Module 8 table, §7.4. *Done when:* docs PR merged.
2. **`sec` VM + spike** (lab-author; security-reviewer: downloads, isolation, guard). Measure and write down here:
   (a) memory with Juice Shop, and with shop + PostgreSQL + a Maven build (Juice Shop stopped); (b) all back
   after a restart and after restoring `clean`, also with a new address; (c) Juice Shop has no way out:
   from its container, a request to the internet, to the computer and to another lab VM fails, and its SSRF
   challenge can't reach them; (d) the CTF flag formula and that the key can be set per setup; (e) the image
   is multi-arch and its digest pullable; another registry for the same digest?; (f) the patched shop builds
   offline from the cached dependencies; time; (g) first boot: time and download. *Stop and ask again* if
   2 GB isn't enough (D58) or Juice Shop can't be closed off (D59).

   **Spike results** (2026-12-17, VM `spike-sec`, 2 CPU / 2 GB / 20 GB, Windows 11, HCS, the cloud-init of
   this step). Neither stop condition was hit.

   | Question | Result |
   |---|---|
   | (a) memory | Juice Shop running: 505 of 1902 MB used, 1395 available; the container 197–198 MB (limit 768 MB), dockerd 96 MB. Juice Shop stopped, shop (`-Xmx256m`, 320 MB) + PostgreSQL running and `mvn clean package` at the same time (sampled every second): at most 921–935 MB used, at least 966 MB available. `clean` itself: 360–420 MB used. |
   | (b) restart, `clean` | After `multipass restart` (new address, .234 → .137): Juice Shop back with the same CTF key, the firewall unit runs before Docker (8.6 s vs 10.9 s after boot), Juice Shop's unit at 11.2 s; the guard answers on the new address (200) and refuses a foreign name (403). After restoring `clean` (taken after the first boot as devlab does: stop, snapshot, start) on a VM with Juice Shop running and the learner's files changed: the `clean` state again (only Docker and the firewall unit run; Juice Shop, nginx, PostgreSQL stopped and disabled; no key), new address (.169 → .51), Juice Shop starts in 11 s with a new key, guard 200/403 from the computer, no way out. `devlab_sec_reset` takes 4–9 s; twice in a row gives the same state (the rules are not added twice). |
   | (c) no way out | Juice Shop's network is a Docker network with `--internal`: the container's only route is its own /24, no default route, no IPv6 address. From inside (`docker exec juice-shop node …`, TCP 3 s): 1.1.1.1:443, 8.8.8.8:53, the computer (gateway 10.97.0.1:22 and :53), another lab address (10.97.0.200:22), the VM's own address (:22, :3000), docker0 (172.17.0.1) all `ENETUNREACH`; the bridge's gateway on the VM (10.250.250.1:22) `timeout` (INPUT rule); `example.com` doesn't resolve (`EAI_AGAIN`). The VM itself reaches 1.1.1.1:443 and example.com at the same moment. Juice Shop's own server-side request (profile image from a URL, the SSRF challenge) to example.com, the gateway, the VM and the bridge gateway: each "fetch failed" in its log. Second wall: with a default route forced into the container's namespace (`nsenter … ip route add default via 10.250.250.1`, as if it had `NET_ADMIN`), every target times out; INPUT and `DOCKER-USER` (both `-i devlab-juice`, set by `devlab-juice-firewall.service` before Docker) counted the drops. The container also runs with `--cap-drop ALL`, `no-new-privileges`, `--pids-limit 256`. Ports can't be published on an internal network, so the guard proxies to the container's fixed address (10.250.250.2:3000). **Choice: the internal network, plus both rules.** |
   | (d) CTF flags | v20.5.0's `lib/utils.ts`: `ctfFlag(text) = HMAC-SHA1(key, text)` in hex, key from `CTF_KEY` (else the file `ctf.key`), text = the challenge's `name` (as in `/api/Challenges`). Flags appear in the "challenge solved" messages with `NODE_CONFIG={"ctf":{"showFlagsInNotifications":true}}`; socket.io replays unread messages to a new connection, so a script can read them. Key `271480ce…`: Juice Shop's message for "Login Admin" = `24dc919552069af5ea3af332790a96fef3ab3125`, `openssl dgst -sha1 -hmac KEY` of "Login Admin" = the same; "Error Handling" `77b57fd0…` = the same. After `devlab_juice_start` with a new key (`d92d06f4…`) "Login Admin" is `421e6814…`, again equal to the hand-made one. The key is set per setup in a root-only env file; a restart of the container empties Juice Shop's progress. The 8.3 fallback (a recorder of solved challenges) is not needed. |
   | (e) image | `bkimminich/juice-shop:v20.5.0` = index `sha256:c9fee339…fedd09` (read from `registry-1.docker.io` `Docker-Content-Digest`, matching Hub's tag list), linux/amd64 + linux/arm64 (+ attestations), each 119 MB compressed in 24 layers; pulled on amd64, the image ID is the index digest; arm64's manifest and largest layer download (HTTP 206). No copy of the project's own outside Docker Hub (ghcr: none), but **`mirror.gcr.io/bkimminich/juice-shop` serves the same index digest**. In the second launch Docker Hub's blobs ran at 17 KB/s for an hour (the slow-pull guard gave up three times and the first boot failed) while mirror.gcr.io gave 3.4 MB/s; so `sec.sh` pulls from Docker Hub, then mirror.gcr.io, by digest (97 s including one 60 s stall window). |
   | (f) offline build | Tested on the **unpatched** source of `apps-v0.6.0` (8.4's patch comes in step 5). `devlab_sec_maven_cache` builds it once (`clean install`, Maven Central; output in `/var/log/devlab-sec-maven.log`) into a 160 MB repository (143 MB with `clean package` only), then again with `-o`; the shop's own jar that `install` adds is taken out. The learner gets a copy in `~/.m2` and `settings.xml` with `<offline>true</offline>`. As `learner` in a namespace with no network (`unshare -n`): `mvn -o package` 4–7 s, plain `mvn clean package` 4–7 s, `mvn clean verify` and `mvn clean install` 6 s each (Maven 3.8.7, OpenJDK 21.0.13). `verify` runs the format check (Spotless with google-java-format), which passes on the unchanged source. Found: with `package` only in the cache build, `mvn clean …`, `verify` (Spotless) and `install` failed offline (their plugins missing). |
   | (g) first boot | Whole `multipass launch`: 841 s and 886 s, 0.60 GB received (all of the boot, base packages included); disk 3.8 GB. Of the 886 s: base packages 3.6 min, nginx/PostgreSQL/JDK/Maven and Docker 3.5 min, Juice Shop 2.7 min (one 60 s stall window on Docker Hub, then mirror.gcr.io), the Maven dependencies 4.2 min, the Juice Shop test 20 s. The downloads set the pace (the Ubuntu archive at ~1 MB/s that day). The launch in between failed: Docker Hub at 17 KB/s and no second source yet (see (e)). |

   Changes against the plan: `guard.sh` changes after all (the name `sec` from inside, and an optional
   address behind the guard, because an internal network can't publish ports); `guard.sh` gets owner module
   8 in `labs-e2e-modules.py`. Juice Shop listens on port 3000 (the guard), so port 80 stays free for 8.4's
   nginx. PostgreSQL and nginx are installed but stopped and disabled in `clean`; only Docker runs. The
   offline build takes seconds, not ~90 s.

   After the review: Juice Shop runs by its digest (not its tag) with `--cpus 1.5`; `devlab_juice_start` takes
   only a 32-hex-digit key and ends by checking the walls (Juice Shop on its network and bridge at
   10.250.250.2, Docker's jump to `DOCKER-USER`, both drops, IPv4 and IPv6, a drop as the first rule about the
   bridge), else it stops Juice Shop again; the firewall unit (also run at every reset) first deletes every
   rule about the bridge, so one a learner put before devlab's doesn't stay, and skips IPv6 with a message
   where it is off; a network with another bridge name or gateway is made again; `devlab_juice_no_way_out`
   returns 2 with its own message when it can't test (no container, no route, a target that isn't
   `IPv4:port`); the reset uses Module 3's `devlab_docker_reset` with Juice Shop as the only pinned image.
   Tested again on `spike-sec`: guard 200/403, no way out, a network without the bridge name is made again at
   start, a learner's ACCEPT rules (v4, v6, one with a comment) are gone after a reset, two resets give the
   same state, a missing drop makes the start fail. A fresh `spike-sec` from these files: first boot 563 s,
   0.62 GB received (Juice Shop straight from Docker Hub this time, no stall), the Maven log there, offline
   `mvn clean verify`/`install` as `learner` 5–7 s, and all of the above again.

   Owner's decisions on the review (2026-12-17): the mirror stays (**D67**), and Juice Shop's guard refuses
   other websites (part of **D59**): `devlab_guard` takes one more rule per service (empty for every other
   service, whose nginx file stays byte for byte the same: checked for Gitea, Jenkins, Prometheus,
   Alertmanager, Grafana), and Juice Shop gets `DEVLAB_GUARD_SAME_ORIGIN`. Tested from the computer through
   the guard: plain GET 200, foreign Host 403, `Sec-Fetch-Site: cross-site` 403, `same-origin` and `none` 200,
   `Origin: http://evil.example`, `null` or the address without its port 403, `Origin: http://<VM>:3000` 200,
   WebSocket with a foreign Origin 403 and with the page's own 101; a login and socket.io polling with the
   page's Origin work, the same login from a foreign Origin 403. Headless Edge loads the shop from the VM's
   address with its products and socket.io's WebSocket (40×200, 7×304, 1×101, no 403). Only Juice Shop's own
   CSRF challenge stops working; 8.3 doesn't use it.

   Last review round: `Sec-Fetch-Site` is only sent over HTTPS, and a link from the lesson page is a
   cross-site navigation, so the rule now refuses cross-site requests only when `Sec-Fetch-Mode` isn't
   `navigate` (nginx's PCRE takes the lookahead): cross-site + `navigate` 200, + `cors`, `no-cors` or no
   mode 403; the Origin check is unchanged. The walls are stricter: devlab's drop must be the **first**
   rule of INPUT and `DOCKER-USER`, and Docker's jump to `DOCKER-USER` the first of FORWARD (v4, and v6 where
   on). That rule check needs no container and runs in the service's `ExecStartPre` (so also at boot and in
   systemd's restarts) and in `devlab_juice_start` before and after the start; the network check only after.
   The firewall script also takes out FORWARD rules and subnet rules about Juice Shop and puts Docker's jump
   first in FORWARD again (Docker keeps its own bridge rules in `DOCKER-FORWARD`/`DOCKER-INTERNAL`, which
   stay). Tested on `spike-sec` with `-I INPUT 1 -j ACCEPT`, `-I INPUT 1 -s 10.250.250.0/24 -j ACCEPT`,
   `-I FORWARD 1 -i devlab-juice -j ACCEPT`, `-I FORWARD 1 -j ACCEPT` and the IPv6 ones: each time
   `systemctl restart juice-shop` and `devlab_juice_start` refuse, a reset puts devlab's rules first again
   (a blanket ACCEPT that names nothing of Juice Shop stays, behind them), and the start passes. After a
   reboot Juice Shop comes up by itself with Docker's jumps intact and not doubled; two resets are the same;
   no way out.
3. **Tools on `ci` and Module 2's VMs + spike** (lab-author; security-reviewer). Pins for Trivy (with the
   advisory check), gitleaks, SOPS; `age`, `nmap`, `fail2ban`, `wireguard-tools` from apt. Measure: (a)
   Trivy's database size, and that an older digest is still downloadable (take the digest of a few weeks ago);
   (b) offline scans give the same result twice and with no network; (c) the planted old base image has
   HIGH/CRITICAL findings with a fix, the clean image none; (d) WireGuard works on HCS and QEMU kernels;
   (e) fail2ban's sshd filter on Ubuntu 24.04 (journal) catches the check's failed logins; (f) setup time on an
   old `ci` VM (D65); (g) `ci`'s memory while Trivy scans, with Gitea, the runner and the cluster running. *Stop and ask again* if an older database digest can't be fetched (D61).
   The tool pins go into their own helper, `vm-lib/sectools.sh`, not into `sec.sh`: `sec.sh` is owned by
   module 8 only and pulls in `docker.sh`, `postgres.sh` and the guard, which `ci`'s and Module 2's cloud-init
   don't need; `sectools.sh` gets the owners of the VMs that use it in `labs-e2e-modules.py`.

   **Spike results** (2026-12-17, Windows 11, HCS, the cloud-init of this step rendered as devlab does;
   VMs `spike-tools` (2 GB, Docker only), `spike-ci` (4 CPU / 4 GB / 25 GB) twice, `spike-web1`, `spike-lb`
   (2 GB) and `spike-db` (1 GB)). Neither stop condition was hit: older database digests download, and `ci`
   never ran short of memory.

   | Question | Result |
   |---|---|
   | pins | **Trivy 0.77.0** (2026-12-01, immutable release). GHSA-69fq-xp46-6x23 (updated 2026-03-30) names the binary v0.69.4, the Docker Hub images 0.69.5/0.69.6, trivy-action < 0.35.0 and setup-trivy < 0.2.6: not this one; Trivy's later advisories are fixed in ≤ 0.72.0. Inside the VM: the pinned SHA-256 = `trivy_0.77.0_checksums.txt` = GitHub's asset digest, and `cosign verify-blob` (cosign v3.1.6, itself checked by digest) accepts the checksum file's bundle, signed 2026-12-01 10:52 UTC by `aquasecurity/trivy/.github/workflows/reusable-release.yaml@refs/tags/v0.77.0`. **gitleaks 8.30.1** (no advisory) and **SOPS 3.13.3** (past every fixed advisory; the open GHSA-jgf3-f6rg-8x3h needs a Vault token, none here): SHA-256 = their checksum files = GitHub's digest; SOPS's checksum file also passes `cosign verify-blob`. amd64 and arm64 pinned; only amd64 run. |
   | (a) database | Each build of `aquasecurity/trivy-db` is pushed to ghcr.io, Docker Hub and ECR with `oras push`, which puts the time into the manifest: **the same database has a different manifest digest in each registry** (and for the tags `2` and `latest`), but the same layer (`db.tar.gz`). So the pin is the layer's SHA-256 plus each source's manifest digest of that build (read from the build's log; the manifests' `created` 10 s apart). **155 MB** to download, **2.0 GB** unpacked (`trivy.db`). Builds of 2026-11-19, 2026-11-20 and 2026-10-17 (four weeks and two months old): manifest and layer still served by **both** ghcr.io and mirror.gcr.io (141 MB in 30 s / 38 s). Download and install 34 s; a second install does nothing (0 s); a wrong layer pin is refused. The build logs, the only place that lists old digests, are kept 90 days. |
   | (b) offline, twice | `devlab_trivy_scan` (`--skip-db-update --offline-scan --cache-backend memory --image-src docker`, …) inside `unshare -n` (no network at all): reports of two runs are identical except `CreatedAt` and the random `ReportID`, for all six images tried. The same as the runner user, from its own `~/.cache/trivy/db` link, and in a real Gitea Actions job. |
   | (c) images | Planted: **`alpine:3.18.0`** (`sha256:02bb6f42…`), a Docker Official Image by index digest from Docker Hub (ECR Public serves the same digest), pulled into `ci`'s Docker in cloud-init: 9 HIGH/CRITICAL with a fix (CVE-2022-48174 busybox CRITICAL, CVE-2023-5363, CVE-2024-6119 OpenSSL, CVE-2025-26519 musl). Second old image for the check's own commit: **`alpine:3.16.0`** (`sha256:686d8c9d…`): 13, six CVEs not in 3.18.0 (CVE-2022-37434 zlib CRITICAL, OpenSSL 1.1 ones), so an ignore list written for the first doesn't hide it. Clean: **`alpine:3.25`** (Module 3's pin): 0, and the database has an `alpine 3.25` bucket, so 0 means something. 3.17.0/3.19.0/3.20.0 also tried (26/6/25). A real pipeline (build `acme/hello`, scan with `--exit-code 1` before any push): `FROM alpine:3.18.0` red with 9 (6 HIGH, 3 CRITICAL), `FROM scratch` (Go 1.26.12 binary) green, 0. The first boot also runs this test offline and fails if it doesn't hold. |
   | (d) WireGuard | HCS kernel 6.8.0-155-generic, module `wireguard` 1.0.0, `wireguard-tools` installed from the cache: tunnel web1 ↔ lb up, handshake, ping 0.4–1.2 ms, on `eth0` only UDP 51820. After `multipass restart` of lb (new address .88 → .91) `wg-quick@wg0` is back and the handshake comes by itself (lb starts it to web1's unchanged address; web1 roams). **QEMU: not available here** (Multipass on Windows offers HCS/Hyper-V and VirtualBox only); Ubuntu's generic kernel is the same on QEMU, so it is expected to work, untested. |
   | (e) fail2ban | fail2ban 1.0.2-3ubuntu0.1 from the cache. Ubuntu's `jail.d/defaults-debian.conf` already enables `[sshd]` with `backend = systemd`, and the defaults are 5 tries in 10 minutes, ban 10 minutes. Six logins from lb as unknown users (`ssh -o BatchMode=yes nosuchuserN@web1`, key only, "Permission denied (publickey)"): each counted once ("Invalid user … from"), lb banned at the 5th, 5.7 s after the first (nftables set `addr-set-sshd`); `fail2ban-client set sshd unbanip` lets it in again. Its journal match names `_SYSTEMD_UNIT=sshd.service` (24.04's unit is `ssh.service`) and works through the other match, `_COMM=sshd`. |
   | (f) older `ci` (D65) | A `ci` made from main ran out of host memory next to the other `spike-ci` (two 4 GB VMs + the computer's own load: the host had 3.7 GB free), so it was deleted and the old state simulated on `spike-ci`: tools, database, links, settings, the three images and `age` (package and cached .deb) removed. `devlab_sectools_ci` then: **209 s, 274 MB received** (one 60 s stall window on Docker Hub, then ECR Public), and the hint "delete it once"; called again: 1 s. So 8.5–8.7's setup timeouts need ≥ 600 s. |
   | (g) memory | `ci` with Gitea, the runner, Docker and the one-node cluster running: 1.38 GB used, 2.5 GB available. Trivy's peak RSS (`/usr/bin/time -v`, as the runner user): 110–120 MB on the Alpine images, 142 MB on `rancher/k3s` (378 MB, 3.7 s), 176 MB with the secret scanner on `registry:3`; at most 1.44 GB used / at least 2.47 GB available. During the two pipeline runs (Go build, Docker build, scan; sampled every second): at most 1.67 GB used, at least 2.24 GB available. Disk: 7.0 of 24 GB used. |
   | first boot | A fresh `spike-ci` from the final files: `multipass launch` 1198 s, 1.33 GB received for the whole boot (this step's share ~0.27 GB and ~3.5 min, as in (f)), cloud-init `done`, its self-test "alpine:3.18.0 9, alpine:3.25 0". After stop, snapshot `clean`, start (as devlab does): Gitea, runner, Docker up, the runner has the three settings, everything ready, offline scans 9 / 13 / 0, and `learner`'s own `trivy image --skip-db-update --offline-scan` works from its link. (A first `spike-ci` failed its first boot at the self-test: `alpine:3.25` was missing, see change (3).) |
   | Module 2 VMs | web1, lb and db (db on the lite size, 1 CPU / 1 GB) boot with `nmap`, `fail2ban`, `wireguard-tools` in the cache, not installed (their share of the cache ~10 MB); first boot 69–119 s. |

   Changes against the plan: (1) **The database's fallback is not "the same digest"** (see (a)): each source has its own manifest digest; the layer's SHA-256 is the pin that counts and is the same from both. mirror.gcr.io/aquasec/trivy-db is Google's mirror of Docker Hub's copy and Trivy's own first source; D61 already names it, so D67 isn't needed for it. (2) **Sizes**: the database is 155 MB, not tens of MB, and 2.0 GB on disk; an older `ci` downloads ~0.3 GB at each Start/Reset, not ~0.2 GB (D65's numbers corrected). (3) `alpine:3.25` is pulled into `ci`'s Docker too: the cluster's image setup takes its local copy away after pushing it to the cluster's registry. (4) Trivy's telemetry and version check and SOPS's version check are turned off (`/etc/environment` and a drop-in for the runner, which jobs inherit): project.md §1 says no telemetry, as `mon.sh` does for Grafana and Loki. (5) The database is shared read-only (`/var/cache/devlab/trivy/db`, linked into `~/.cache/trivy/db` of root, `learner` and `gitea-runner`; Trivy opens it read-only), so the 2 GB are on disk once; checks use `devlab_trivy_scan`, which writes nothing. (6) Owners in `labs-e2e-modules.py`: `sectools.sh` 5, 8 (after the review Module 2's cache files list the three packages in their own `devlab_apt_cache` call and don't use it); Module 2's VM and cache files 2, 8 (web2 2); `ci`'s files and everything its cloud-init sources (`jenkins.sh`, `hello-repo.sh`, `gitea.sh`, `k8s.sh`) get 8, because the self-test requires a file's owners to cover everything it uses. For step 4: fail2ban's defaults already equal 8.2's "5 tries, 10 minutes", so 8.2 should ask for other numbers (and `ignoreip`), or its check proves nothing about the learner's settings.

   After the reviews (code-reviewer, security-reviewer, tester): `ci`'s first boot no longer fails when the
   tools can't be had (Module 5 doesn't need them; logged, and 8.5–8.7's setup downloads them, strictly); the
   database falls back to tag `2` when the pinned build is gone (D61, risk 4); `TRIVY_SKIP_DB_UPDATE` and
   `TRIVY_SKIP_JAVA_DB_UPDATE` join the settings for logins and the runner, and `metadata.json` gets its
   `DownloadedAt`; database downloads give up on a crawling or silent source (docker.sh's 5 MiB in 60 s, one
   retry within 2 minutes; manifests at most 64 KiB, the layer at most its own size); the links into users'
   homes are made as the user; temporary folders are cleaned by traps and swept at the next run. Tested on
   `spike-ci` from `clean` (2026-12-18): the upgrade from step 3's `clean` (2 s; the runner restarts once
   for its new settings); with the network up, `learner`'s plain `trivy image -q --scanners vuln
   alpine:3.18.0` and the same in the runner's environment make **no** network connection (`strace`: 0 inet
   `connect`, only Docker's socket) and use the pinned database; before this round such a plain scan saw
   `DownloadedAt` empty, called the database "may be corrupted" and replaced the learner's link with a fresh
   download from mirror.gcr.io. An image with `jenkins.war`: the plain scan and `devlab_trivy_scan` stop with
   "Unable to initialize the Java DB … '--skip-java-db-update' cannot be specified on the first run", no
   download, no connection. Both pinned manifests made wrong: ghcr 404, mirror.gcr.io 429 (three tries), then
   tag `2` from ghcr in 39 s, stamped "unpinned 2026-12-17 …", ready, self-test 9 / 0, and `devlab_sectools_ci`
   says so. A wrong Trivy SHA-256: the first-boot function returns 0 inside `set -e` with its warning,
   `devlab_sectools_ci` returns 1. The runner's `~/.cache/trivy` and `learner`'s `~/.cache` replaced by links to
   root-owned folders: both folders untouched, both users get real folders with the link. `kill -KILL` during
   the database download leaves a 75 MB temporary folder, which the next run sweeps; `kill -TERM` leaves
   nothing. `trivy.db` removed: not ready, repaired in 27 s. ghcr dropped: on to mirror.gcr.io after one 20 s
   connect timeout (46 s in all); ghcr's blob CDN at 80% packet loss: "Operation too slow" twice, on to the
   mirror after 149 s (176 s in all). A second `devlab_sectools_ci`: 1 s.

   Last review round (2026-12-18, `spike-ci` from `clean`): the fallback needs a 404 or `MANIFEST_UNKNOWN`
   from every source (both sources answer an unknown digest that way). Both pinned manifests 404: tag `2`
   taken (ghcr's build of 19:43, 87 s), stamped unpinned. ghcr answering 503, or black-holed, with the mirror
   404: nothing taken, state missing, rc 1. ghcr black-holed with the mirror serving the pin: pinned (63 s).
   Tag `2` older than the reference (reference moved to 2026-12-18): both refused, rc 1; a manifest without the
   date or with a bad one: refused. Crafted archives (served through a stand-in fetch): `trivy.db` as a
   symlink to a root file, as a hardlink, twice, as a folder, and above the cap: all refused, no leftovers,
   the link's target untouched. The settings are written before any download: with the database failing in
   the first-boot function, `/etc/environment` and the runner (after its restart) still have all five, and a
   plain `trivy image` stops with "--skip-db-update cannot be specified on the first run" instead of
   downloading. Repair at a lab's Start: 89 s; then 1 s, and a third run changes no file. A failing self-test
   at a lab's Start says "devlab's own test of Trivy failed on this VM …; please report it."
4. **Labs 8.1, 8.2** + `course.yaml` module 8. Then measure the labs-e2e time of the job.

   **Results** (2026-12-18, Windows 11, HCS, VMs `spike-db`, `spike-web1`, `spike-lb` on the **lite** size (1 CPU,
   1 GB) as CI uses, from this step's cloud-init rendered as devlab does; scripts run as root over SSH from the
   computer as devlab does, `/etc/hosts` block as `HostsFileSync` writes it; the cycle by hand, because
   `LabCycleVmTest` names its VMs `devlab-*` and would take over the owner's own VMs).

   | Question | Result |
   |---|---|
   | cycle | Both labs: setup → check FAIL → solve → check PASS → restore `clean` + setup → check FAIL; setup run again on a solved VM → check FAIL, solve → PASS; check clicked twice; a check stopped half way (8.1: counter table and lb's route left; 8.2: lb left banned) → the next check cleans up and passes. Every tutorial `run` block run as `learner` on the VM its text names, from the start state. |
   | 8.1 times | restore 3 VMs 40–46 s; setup 41 s (db 14–19, web1 23–26, lb 0–1); check 38 s before solving (db 8, web1 24, lb 5, db 1), 37–39 s after; solve 27 s (db 5, web1 22). |
   | 8.2 times | restore 2 VMs 26 s; setup 34 s (web1 24–30, lb 2–5); check 53 s before solving (lb's 30 s wait for a ban that doesn't come), 9 s after; solve 18 s. A learner who only firewalls web1 makes lb's scan slow (filtered ports): 87 s with `--min-rate 1000`, so the scan uses `--min-rate 3000 --max-retries 1`. |
   | 8.1 boot order | A real reboot of db with the solution: `wg-quick@wg0` 8.0–8.6 s, then `postgresql@16-main` (listens on 127.0.0.1 and 10.99.0.1). Without the drop-in, PostgreSQL started **before** the tunnel (7.6 s vs 7.8 s) and still got 10.99.0.1, only because its start took 3 s on one CPU: a race. So the check doesn't rely on a restart alone: it reads systemd's ordering (`systemctl list-dependencies --after postgresql@16-main` contains `wg-quick@wg0`, or `net.ipv4.ip_nonlocal_bind=1`), and restarts both in one transaction. On Ubuntu `postgresql.service` is a wrapper (`ExecStart=/bin/true`) that comes *after* `postgresql@16-main`, so a drop-in there doesn't help; the check says so. Also seen: db got a new address on its first restart; web1's tunnel came back when the check restarted `wg-quick@wg0` (it resolves `db` again). |
   | 8.1 by result | `wg show` of the peer can't be compared across VMs in a check, but a fresh handshake on both sides proves each knows the other's public key. "From lb, the WireGuard port doesn't answer" proves nothing (WireGuard never answers a packet it can't read), so lb sends five UDP packets and db counts them in an nftables chain at the highest input priority, behind every firewall chain (ufw's included): 0 needed. "5432 only on `wg0`" by result: lb adds a route to 10.99.0.1 via db (taken back in a trap) and connects: Linux answers on any of its addresses whatever card a packet comes in on (rp_filter is loose, 2), so with `ufw allow 5432/tcp` lb got in, with `allow in on wg0` it didn't. The shop's connection to db was TLS 1.3 with Ubuntu's snakeoil certificate (`sslmode=prefer`, nothing verified), not plain text; the README says so. Right after the fix, old connections to db's normal address send their last packets for up to a minute (LAST-ACK retransmits), so the capture counts new connections (SYN to 5432), not every packet. |
   | 8.1 wrong solutions | each fails only its own line: `ufw allow 5432/tcp` (routed probe), `ufw allow 51820/udp` (counter 5), private key 644 (key line, with the file named), drop-in on `postgresql.service` (order line, with the wrapper hint), `listen_addresses='*'`, the setup's subnet rule left in `pg_hba` (line number named). |
   | 8.2 numbers | Ubuntu's sshd jail: 5 tries, `findtime` 10 minutes, `bantime` 10 minutes. The lab asks for **at most 3 tries within at least 10 minutes and a ban of at least 1 hour**, plus devlab's address in `ignoreip`: installing fail2ban alone passes "runs", "jail on" and `findtime`, and fails the ban test (3 failed logins, no ban), the ban length and `ignoreip`. 3 failed logins as unknown users from lb: counted 3, banned 3 s after the third with `maxretry = 3`; `banip --with-time` gives the ban's length (600 s with the default, 3600 s with `1h`). `ignoreip = 10.97.0.0/24` (the whole network): lb isn't banned, and the check names the reason. |
   | 8.2 leftovers | `nmap -sV` from lb names `redis`, `jdwp` (Java 21.0.13) and `SimpleHTTPServer 0.6 (Python 3.12.3)`; the shop's port is `unknown` (Tomcat's 400 page), so the learner asks it with `curl`. One JVM holds two of the ports (HTTP with Actuator, JDWP), as a developer would leave it. Closing by binding works too (`SERVER_ADDRESS=127.0.0.1` and JDWP on `127.0.0.1:PORT`: pass); JDWP bound but HTTP still on every address: fail (the check waits for the shop's HTTP port after its restart, up to 120 s). A unit stopped but still enabled: the check starts it for a moment, sees it on every address, fails, stops it again. Only ufw in front: the scan passes, the `ss` line fails. Answers: a wrong program and a port that isn't a leftover are named. After a reboot of the solved web1 everything passes. |
   | e2e time | Measured here (lite, HCS, without creating the VMs): **8.1 ≈ 5.1 min** (start/restore + setup + check + solve + check + reset + check), **8.2 ≈ 4.2 min**. Creating `lb`, `web1`, `db` once: first boot 46–91 s each (`systemd-analyze`), ~4–6 min with devlab's snapshot steps (step 3: 69–119 s per launch). So the Module 2 part of the job (8.1, 8.2, later 8.8 at an estimated 5–7 min) is **~20–25 min** locally (not measured on GitHub's QEMU runners; the first `labs-e2e` run of this PR gives that number). With `sec` (first boot 563–886 s, step 2) and 8.3/8.4, and `ci` (1198 s, step 3) and 8.5–8.7 (pipelines in every check), the whole Module 8 job is estimated at **80–100 min**, over the 60 minutes of D42: the step 9 split is needed. Recommended: `8a` = `lb`/`web1`/`db` (8.1, 8.2, 8.8) and `8b` = `sec` + `ci` (8.3–8.7), and `8b` measured again after step 7 (it may need `ci` alone). |
   | 8.2 numbers, decided | Because of step 3's finding (Ubuntu's defaults already equal the old plan's "5 tries, 10 minutes"), 8.2 asks for **at most 3 tries, `findtime` ≥ 10 minutes, `bantime` ≥ 1 hour**, plus devlab's own address in `ignoreip`. Decided in step 4 and accepted in PR #94's review. |
   | 8.2 leftovers, accepted | The Actuator copy of the shop and `http.server` answer HTTP without a login on web1's address, as D51's case: random ports (10000–31999), fake data only (a fake backup folder, the staging shop's own config), and Redis and JDWP are not HTTP, so a web page in the learner's browser can't talk to them. Accepted in PR #94's review; they live only while 8.2 is open (Reset or another lab's setup removes them). |
   | review fixes (PR #94) | `devlab_peer_ip` in every script of 8.1/8.2 that targets another VM; the WireGuard key goes to `grep` on stdin; no learner-made string (file names, `findtime`, answers, addresses) inside a `check` command, only 0/1 flags (names go to `info`); `systemctl daemon-reload` before the checks' restarts; `ports.txt` takes list markers and `web1:PORT`, accepts `share`/`backup` and `staging`, and wants the two Java ports told apart (lines for other ports count as wrong); 8.1 INFO names the file that sets `listen_addresses`. Both cycles again: 8.1 ≈ same times (check 4+27+8+0 s after solving), 8.2 check 8+3+1 s. |
   | other | `redis-server` (7.0.15, ~1.5 MB) added to `web-cache-cloud-init.yaml` (both web VMs; an older web1 downloads it at 8.2's Start). The 8.2 leftovers need no other new package: the shop's jar and Java come from `shop.sh`'s cache, Python from the image. lb gets `nmap` in setup (the check needs it; installing it is no lesson here). The solution of 8.1 swaps the two public keys through a one-shot helper on db (port 51999, only for web1), because each machine makes its own key and `solve.sh` runs on db before `solve-web1.sh`. |
5. **Labs 8.3, 8.4.** 8.4: build the **patched** source offline again (as `learner`, `unshare -n`; step 2
   only built the unpatched one), and if the patch adds a dependency or plugin, add it to the cache build.
   8.3: test its "Open Juice Shop" link by clicking it in the devlab UI (a new tab from 127.0.0.1), not with
   a typed URL, so the guard's rule for other websites is tried the way learners meet it.

   **Results** (2026-12-23, Windows 11, HCS, VM `spike-sec` and a clone of it; scripts run as root over SSH as
   devlab does).

   | Question | Result |
   |---|---|
   | cycle | Both labs: setup → check FAIL → solve → check PASS → setup again → check FAIL. 8.3: setup 12–16 s, check 1 s, solve 1 s. 8.4: setup 22–24 s (the build about 6 s), check 11–17 s, solve 14 s. Every tutorial `run` block run as `learner`; none of 8.3's solves a challenge. A solved 8.4 still passes after a reboot, and after a check that was killed. |
   | offline build | The patched source builds as `learner` in a namespace without network (`unshare -n`). The patch needs no new dependency or plugin, so the cache build stays as it is. |
   | 8.3 answers | Fail only their own line: a wrong, a second or no category, a typo in a flag, a missing line, flags of an earlier Start, Juice Shop stopped, a firewall rule in front of devlab's. Pass: Windows line ends, upper case, list marks, `A07`, `A05:2025 - Injection`, Juice Shop's own category names. The solution reads the flags from Juice Shop's own messages, not from the key. |
   | 8.4 only inside `sec` | The shop, nginx (port 80) and PostgreSQL listen on 127.0.0.1 only, so no web page in the learner's browser and no other machine reaches the vulnerable shop (D51 needs no exception here); the lab has no link. |
   | 8.4 patch | A new search that glues SQL from text, a migration for the table `staff_notes`, `include-trace` for errors, every Actuator page open with `env`'s values and the heap dump. Setup adds three products whose names break filters (`Captain's mug`, `Union Jack towel`, `Select blend coffee -- dark roast`). |
   | 8.4 wrong solutions | Each fails only its own line: quotes stripped in the code (apostrophe search), a filter in nginx only (the direct address), `exclude: env,heapdump` (the other pages, named), stack traces left on, the password not changed, `trust` in `pg_hba.conf`, the notes deleted, a jar not built from `~/shop-src`. A jar that doesn't start ends the check in 13 s with an INFO. |
   | review fixes (PR #95) | 8.3 accepts flags of other challenges of the same setup. 8.4's check reads the database with PostgreSQL's own functions only, since the injectable user owns the database; the answer files are read as normal files of limited size; setup makes PostgreSQL new when `pg_hba.conf` lets a wrong password in or the right one not (tested with `trust` for `shop`). The shop's unit has no start limit, so a learner's restart after a mistake is never refused; the check gives up after three failed starts (26 s). The leaked password under another user name fails. Juice Shop shows a flag only once: the texts say to copy it first and how to show it again (`/rest/repeat-notification`). More INFO lines: a jar built but not installed, passwords that differ, the leaked one still in use. |
   | e2e time | Module 8's job on GitHub (PR #95, a fresh `sec` included): 23 min for all four labs; 8.1 526 s, 8.2 303 s, 8.3 220 s, 8.4 131 s. |
   | 8.3 link | Lab started by devlab on a fresh `sec`; "Open Juice Shop" clicked on the lesson page (headless Edge, a real mouse event): a new tab with the shop, 128 requests and none refused, also after a reload; the green message shows the flag; `bid` = 2 in the session storage shows the other basket. |
   | `sec`'s first boot | A fresh `sec` made by devlab sat for more than 15 minutes in the Maven step: one connection to Maven Central was dead, and Ubuntu's Maven waits 30 minutes for an answer (`maven.wagon.rto`), longer than devlab's launch limit of 29. The cache build now waits 60 s and then tries again (a server that never answers: an error after 5 s with a limit of 3 s, still hanging without one). |
6. **Labs 8.5, 8.6.**

   **Results** (2026-12-23, `spike-ci`: 4 CPU / 4 GB, HCS, from `clean`; run by hand over SSH, not through
   the devlab app):

   | What | Result |
   |---|---|
   | full cycle | Setup, check fails, solve, check passes, solve and check again. 8.5: setup 25 s, check 30–33 s. 8.6: setup 28 s, check 18–33 s. Every tutorial command run as `learner`. A check killed after 9 s (8.5) and 12 s (8.6), then a normal one: passes. |
   | 8.5 HIGH only | The second old image has a CRITICAL hole too, so a gate with `--severity CRITICAL` passed the first version (code review). The check pushes a third commit: today's Alpine whose package list names `zlib` 1.3.1-r0: two HIGH findings with a fix, no CRITICAL. |
   | 8.5 wrong solutions | No `--exit-code`, `continue-on-error`, a scan after the push, a push under another tag before the scan, an ignore list for the planted image, CRITICAL only: each fails the right lines. Accepted: a newer Alpine, a scan without `--ignore-unfixed`. |
   | 8.6 fake key | The check demands that the fake is ignored, and that a new key in the same file and a token removed again still turn a pull request red. It also accepts the two *rotated* leaks ignored by fingerprint (the plan said "only the known fake"): a gate that scans the whole history needs that, and it hides nothing new. |
   | 8.6 rotation | The pipeline pushes as `deployer`; the check starts `ci.yml` by hand (`workflow_dispatch`) to see that `REGISTRY_TOKEN` holds a new, working token. |
   | 8.6 wrong solutions | `gitleaks dir`, one commit fetched, the whole history with the old leaks not ignored, the fake ignored by file or by rule, the job not required, a wrong pattern, no protection: each fails the right lines. `leaks.txt`: 12 variants (short commits, fingerprints, a table, another order; one missing, one too many, a wrong rule, the same line three times, …) judged right. |
   | shared helper | `devlab_hello_check_cleanup` finds the check's pull requests by `head.label`: once a branch is deleted, Gitea's `head.ref` is `refs/pull/<n>/head`, and they stayed behind (code review; seen in the VM). |
   | what the tester found | 8.6 passed with a pipeline whose push job was skipped, even with a rubbish token. Now the registry has to show a new push of the newest commit's image, made by `deployer` (every push of a tag gets a new number there). 8.6 also checks that `main` still needs the job `test` and takes no direct push. 8.5 missed bad images pushed under another image name, or onto a tag that was there before: now every push in the registry counts. Both checks wait for Gitea after a restart. All of these cases were run again and are judged right, also the tester's valid pipelines. |
   | left as it is | The learner is an administrator of the repository and can merge a red pull request by force; the README says so. A killed 8.5 check leaves some local Docker images. An image without its package list shows Trivy nothing. |
   | GitHub's runner | 8.5: 439 s, 8.6: 199 s, the whole job 29 min (before the tester's fixes). |

7. **Lab 8.7.**

   **Results** (2026-12-23, `spike-ci`: 4 CPU / 4 GB, HCS; run by hand over SSH, not through the devlab app):

   | What | Result |
   |---|---|
   | full cycle | Setup 42 s, check 21–36 s. The task's lines fail before, everything passes after `solve`, twice. Every tutorial command run as `learner`. |
   | the private registry | A package is as visible as its organization, so `acme` is private: checkout, push and the web page still work, the cluster pulls as `puller`, who may only read packages, and nobody else can. |
   | wrong solutions | Applied by hand only, only the pipeline's key, the whole file encrypted, a rule that fits no path, `deploy` without checkout, a wrong `SOPS_AGE_KEY` (also with a step that may fail), `acme` public again, committed in plain first, the decrypted Secret in the log: each fails the right lines. |
   | accepted | `stringData`, a third key of the learner's own, `sops -d`, a server-side apply. |
   | killed check | After 6, 12 and 18 s: the next check passes, `main`, the pods and the cluster's Secret are as before. |
   | killed check, then the learner's work (2026-12-24) | A learner who had pulled the check's commit and changed the Secret on top lost the change: the next check took the Secret for its own and put the old one back. Now the check also keeps what it brings to the cluster itself. Only if the cluster has exactly that login does the old one come back; otherwise only the check's entry goes. Everything else in the Secret stays as it is in the cluster. With `main` protected in between (status 2), both files stay until the check's commit is off `main`. The logic was tested in a plain bash with a stubbed `kubectl` (29 cases), and in a `ci` VM on 2026-12-26: two checks in a row, a killed check, the learner's change on top of it, a runner that stands still, protected `main`, and a pipeline with `--server-side`: all as before each time. *Known limit:* the check goes by the login's value. If the learner's pipeline doesn't apply the file yet, a check is killed, and the learner adds the missing step on top of its commit, the cluster has exactly the check's login, and the old one comes back once; their next run of the pipeline brings theirs. |
   | after the reviews | The search for the token also covers commits that a force push has hidden (Gitea still serves them; each has a run) and every attempt of a run that was started again. New hints: a rule for `data` only or without `^` and `$`, a file that isn't one YAML document, a commit that started no run. An empty value counts as nothing to encrypt. All cases above were run again from a clean start and are judged right. |
   | left as it is | A Secret that is applied after the new image passes, and so does a decrypted Secret in `$GITHUB_STEP_SUMMARY`. A hidden commit without a run isn't found. Not tried: artifacts, forks, a `ci` VM that has to download the tools first. |
   | 8.8, from its last review | lb: a password that sshd takes only from devlab's address (a `Match` block) now fails its own line; tried on the VMs with `Match`, with the old settings and with the solution. `AuthenticationMethods publickey` is accepted, as before. |

8. **Lab 8.8** (boss).

   **Results** (2026-12-23, `spike-lb`, `spike-web1`, `spike-db`: 1 CPU / 1 GB each, HCS; run by hand over
   SSH, not through the devlab app):

   | What | Result |
   |---|---|
   | full cycle | Setup about 50 s in all (VMs there, packages in the cache), check about 75 s (db 6 s, lb 48 s, web1 20 s). All six weaknesses fail before, everything passes after `solve`, and after hint 3 done by hand as `learner`. All tutorial commands run. |
   | wrong solutions | Each fails its own lines. db: only `pg_hba.conf`, only the IPv4 rule deleted, only lb denied, a whole network allowed, the script in a folder everybody can write, the script owned by `learner`, the job deleted, the script emptied, cron off, the exporter stopped. lb: a drop-in that sorts after the legacy one, only `PasswordAuthentication no`, `learner`'s sudo removed. web1: the key moved to `authorized_keys2`, the old copy left, nginx `location /actuator/` alone (`/actuator;x=1/env` still gets through). |
   | devlab's way in | `PermitRootLogin no`, `AllowUsers learner`, `AllowUsers root`, `AddressFamily inet6`, `UsePAM no`, only RSA keys, `ForceCommand`, `MaxSessions 0`, `ChrootDirectory`, a revoked key, another port: the check doesn't restart sshd and says why. The tester found that only RSA keys locked devlab out while the check said PASS. Since then a second sshd on a port of `127.0.0.1` tries the files first, and is asked with the public keys whether it would let devlab and the terminal in. The trial ends by itself, and a check stopped in the middle can't leave one that answers with old settings (both reviews). The same runs on db and web1, where a wrong setting would only show after the next restart. Not covered: ciphers or key exchanges that devlab's SSH client doesn't know. |
   | accepted | The backup as a systemd timer, `AllowUsers root learner`, `shop.env` as 600 root, the key behind a `#`, `location /actuator`, Actuator on its own port. |
   | firewall rules | The scan from lb can't see a rule for IPv6 or for other machines, so `check-db.sh` also reads `ufw status` (code review), and only web1's address of today may be in it (tester); so a rule for its tunnel address without `on wg0` fails too. |
   | also from the tester | Now fail: other Actuator pages open (`include=*` without `env` and `heapdump`), the password in a unit's `Environment=` (`systemctl show` tells it to everybody), the stranger's key at `learner`. Now accepted: a short new password (with a hint), a cron file with its own `PATH`. Left as they are: the password in a compressed copy, a backup planned for a day that never comes. |
   | killed, repeated | Setup killed on web1 after 10 s, then all setups: works. Check killed on db after 5 s: no extra backup file stays. Setup on a solved lab: works. |
   | new addresses | All three VMs restarted, all got new addresses: the shop lost its database until the learner's firewall rule had web1's new address, as the README says and the check's INFO explains; then everything passes. |
   | not measured | Downtime: with one web server, a repair in the shop needs a restart. `audit.md` is only checked for "not empty". The leaked password's change is an INFO, not required (8.4 teaches it). |
   | D51 | `env` and `heapdump` are open through lb's port 80 until the learner closes them, as in 8.2: they show only this throwaway shop. |
9. *(Only if needed)* **labs-e2e split** `8a`/`8b` (release-engineer), as soon as a job passes 60 min.
   Not needed: with all eight labs the job took 52 min 31 s (PR #99, 2026-12-23; 8.1 553 s, 8.2 315, 8.3 239,
   8.4 137, 8.5 557, 8.6 279, 8.7 239, 8.8 616).
10. **Release v0.7.0**: notes, README, 8.3 and 8.8 by hand with the packaged app on Windows, security review
    of everything since 0.6.0, tag after the owner's yes.

   **All modules in CI** (2026-12-23, labs-e2e run 51226067052 on 594dbd3): all 60 labs pass; the longest job is
   Module 8's with 51 min. The tag goes on the commit that adds these lines: only the notes and this plan changed
   since that run. What M12 merges afterwards isn't part of 0.7.0.

   **Packaged app on Windows 11** (2026-12-23; built from the release branch with its own home folder, new VMs,
   `devlab start/check/reset`; the solutions were run over SSH): 8.3: start 344 s with creating `sec` (its first boot
   passes with Maven's `-C`), 1 of 6 checks pass before, all after, twice; reset 45 s. 8.8: start 334 s with creating
   three VMs, 13 of 22 pass before (exactly the six weaknesses and the report fail), all after, twice; check 75 s,
   reset 159 s. Seen in Edge: Juice Shop's page loads two fonts from Google in the learner's browser; 8.3, the
   README and the notes say so.

   **Security review of everything since 0.6.0** (2026-12-23, by reading, no VM): nothing blocking or high. Done
   because of it: 8.2 says to click Start machines *before* scanning; Maven checks Maven Central's checksums
   strictly (`-C`); 8.3 warns about real passwords. Can wait, for a later release: `devlab_peer_ip` proves "a direct
   neighbour with port 22", not "this is web1", so after a restart a VM of the learner's own that got web1's old
   address could be scanned (sync the addresses at every Check, or compare host keys); 8.1's database password is
   the same everywhere (throwaway data, only lab VMs reach it); no list of our own checksums for the Maven files.

   *Released (2026-12-23):* tag `v0.7.0` on f8dce65 → `release.yml` built all eight packages, smoke-tested the app
   on each of the four systems, and published them with `SHA256SUMS`; the downloaded files all match it, and the
   Windows zip starts, says 0.7.0 and lists 60 labs.

Each lab step ends as in Module 7: solved twice, every tutorial command run as `learner`, likely wrong solutions
tried (each fails only its own lines), the check killed half way and run again, setup on a solved VM;
`tester` and `code-reviewer` before the merge; `security-reviewer` for 8.2, 8.3, 8.4, 8.8 and the steps 2–3.

## Risks
Answered by the owner (2026-12-17): D64 keep root login by key; D65 slow Starts with a hint; TLS/HTTPS is
left to the Capstone (no lab here uses certificates), so the module keeps eight labs.

1. **8.3: the CTF key is in the container's environment**, so a learner can read it with `docker inspect`
   (`learner` is in the `docker` group; `sudo` works too) and make every flag; the env file itself is root's
   only. Accepted: the learner owns the VM and only cheats themselves; the
   check is there to show progress, not to stop a determined learner.
2. **8.3: Juice Shop's own categories are not OWASP Top 10:2025** (Confidential Document is "Sensitive Data
   Exposure" there). The README lists the five challenges by name, the tutorial teaches the 2025 category of
   each, and the check accepts the 2025 category and Juice Shop's own name for it.
3. **8.1: boot order.** If PostgreSQL starts before `wg0` exists, it can't listen on the tunnel address. The
   tutorial shows the fix (`After=`/`Requires=wg-quick@wg0` for PostgreSQL), a hint repeats it, and the
   spike of step 4 reboots db once to see what the check must test.
4. **Trivy's database** may not keep old digests (D61); then the fallback is the database of the VM's creation
   day (tag `2`, stamped "unpinned"), frozen in `clean`, and the nightly run can change when a new VM is
   made. Built in step 3 and tested with both pinned manifests made wrong. Measured 2026-12-17: builds of
   four weeks and two months before were still served.
5. **Juice Shop** is not an official image, so no ECR copy; the project publishes it only on Docker Hub
   (anonymous limit). **D67** (owner, 2026-12-17): the same digest from `mirror.gcr.io`, Google's public
   mirror of Docker Hub, as the fallback; bumps read the digest from Docker Hub only. Accepted: Google sees
   the pull when the fallback is used, and a digest nobody pulls for a long time may drop out of the mirror
   (availability only: the digest still guards the content).
6. **8.4 changes Java code.** For a DevOps learner the tutorial shows the line and the fix; the lab is about
   finding it, proving it and rotating the leaked password.
7. **arm64:** not tested here (as D25); Juice Shop's image says it has arm64.
8. **CI time:** close to 60 minutes; step 9 is likely.
9. **`ci`'s first boot is long:** 1198 s (~20 min) for a fresh `ci` on a good connection in step 3 (1.33 GB;
   Module 8's share ~0.27 GB and ~3.5 min), against devlab's launch limit of 29 minutes
   (`multipass launch --timeout`, then up to 30 more minutes for `cloud-init status --wait`). A slow
   connection may pass the launch limit. No engine change in this module; if it happens in practice, raise
   the limit (a small Java change) or move parts out of the first boot.

Sources: [Trivy advisory GHSA-69fq-xp46-6x23](https://github.com/aquasecurity/trivy/security/advisories/GHSA-69fq-xp46-6x23),
[Aqua on the Trivy attack](https://www.aquasec.com/blog/trivy-supply-chain-attack-what-you-need-to-know/),
[Trivy offline use](https://trivy.dev/docs/v0.56/advanced/air-gap/),
[OWASP Top 10:2025](https://owasp.org/Top10/2025/0x00_2025-Introduction/),
[Juice Shop](https://owasp.org/www-project-juice-shop/), [Juice Shop v20](https://owasp.org/blog/2026/05/13/juice-shop-v20.html),
[Juice Shop downloads](https://sourceforge.net/projects/juice-shop/files/v20.0.0/).
