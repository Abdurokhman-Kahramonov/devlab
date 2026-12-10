# Plan: M7 — Module 3 "Docker" → v0.3

Status: **approved** (2026-12-10): the owner took D26–D33 and the smaller choices as recommended.
Step 1 wrote them into project.md (§7.4, §11, §13, §14, §17).

## Goal
Learners work with Docker the way a developer or ops person does on one Linux server: run and
manage containers, write Dockerfiles for a Java app and a Python app, wire a multi-service stack
with Compose, shrink an image with a multi-stage build, fix slow builds caused by layer caching,
run a private registry, and finally bring up the whole stack on a server that has no Docker yet.
Eight labs on one VM, `docker`. Released as **v0.3**.

**Done when:**
- every Module 3 lab (3.1–3.8) passes the real-VM cycle `start → check FAIL → solve → check PASS
  → reset → check FAIL` (`LabCycleVmTest`), locally (Windows/HCS) and in the `labs-e2e` Module 3
  job; Modules 1 and 2 stay green;
- `devlab lint` and shellcheck are green;
- every lab has `TUTORIAL.md` (6.7), `README.md`, 3 hints and `solution/`; every `run` command of
  every tutorial has been run on a real `docker` VM as `learner`;
- `apps-v0.3.0` is published (django-blog and shop source tarballs, SHA-256);
- v0.3.0 is published by `release.yml` (installers contain Module 3), and 3.4 and 3.8 were done by
  hand with the packaged app on Windows (HCS). macOS/Linux as in D25 (CI build + smoke test only)
  unless a machine is available.

## Design

### Course
`labs/course.yaml` gets module 3: `dir: 03-docker`, title `{ en: "Docker", uz: "Docker" }`. Added
in the first lab PR (step 4), so the course page never shows an empty module (as in M6 step 6).
Lab format, `VmProvider`, URLs and CLI stay unchanged.

### Labs (refined §13 table)
All labs: `vms: [docker]`, `profile: lite` (the VM has a fixed size, see D26, so they work on
8 GB hosts), setup as root and idempotent, answers in `/var/lib/devlab/<lab>/` (mode 700). The
learner works as `learner`, who is in the `docker` group (D27). Labs start from `clean`, so
nothing a learner built in one lab exists in the next: setups put the needed inputs in place
(a working Dockerfile, an image) where a lab builds on an earlier one. Every check that creates
something (containers, images, temp folders, a `down`/`up`) removes or restores it in a `trap`.
Fixed names (containers, images, volumes, services, ports) are given in each README so the
check can find them.

| ID | Diff. / min | Requires | Scenario (setup) | Learner does | Check verifies |
|---|---|---|---|---|---|
| 3.1-run-containers | easy / 30 | 1.4, 2.1 | `~/site/index.html` (with a random line); a running container `legacy-app` (`alpine`) that printed a random token to its log once and holds a second token in `/srv/secret.txt` inside the container | Run `nginx` as container `web`: VM port 8080 → 80, restart `unless-stopped`, memory 128 MB, 0.5 CPU, a named volume `site` at `/usr/share/nginx/html` holding the given page; read the token from `docker logs legacy-app` and the one inside it with `docker exec`; write both to `~/answers/`; remove `legacy-app` | `docker inspect web`: running, image is the pre-pulled nginx, port binding 80/tcp → 8080 on all addresses, restart policy `unless-stopped` (or `always`, INFO), `Memory` = 134217728, `NanoCpus` = 500000000, a mount of type `volume` named `site` at the html path (a bind mount fails with an INFO); `curl <vm address>:8080/` equals `~/site/index.html` byte for byte; the page is in the volume itself (read with a throwaway `alpine` container that mounts `site`); both tokens right; no container named `legacy-app` |
| 3.2-dockerfile-shop | medium / 30 | 3.1, 1.6 | `~/shop/shop.jar` (the released jar, D30); nothing else | Write `~/shop/Dockerfile`: JRE base (`eclipse-temurin:21-jre-noble`), non-root user, jar copied in, `EXPOSE 8080`, exec-form `ENTRYPOINT`; build `shop:1.0`; run it as container `shop` on VM port 8080 | image `shop:1.0` exists; its first layers equal the pre-pulled JRE image's layers (a JDK base fails, INFO names it); `Config.User` not empty/`root`/`0`; `8080/tcp` exposed. The check runs its **own** container from `shop:1.0` (random name, no published port, reached at its container IP): `/actuator/health` UP within 90 s, `GET /` reports the released shop version; PID 1 in the container is `java` (`/proc/<State.Pid>/comm`); `docker stop -t 10` returns in < 5 s with exit code 143 (a shell-form entrypoint takes 10 s and exits 137: FAIL + INFO "exec form"). The learner's container `shop` runs and `/api/products` answers on `<vm address>:8080` |
| 3.3-containerize-django | medium / 40 | 3.2 | `~/blog`: the django-blog source (D29) with `requirements.txt` (pinned, hashes) and a `.env` holding a `SECRET_KEY` | Write `~/blog/Dockerfile` (`python:3.13-slim`, `pip install --no-cache-dir`, non-root user, `DATA_DIR=/data`, an entrypoint that runs `migrate` and then `exec gunicorn` on 8000, `.env` not copied in); build `blog:1.0`; run container `blog` on 8000 with volume `blog-data` at `/data` and `--env-file .env` | image `blog:1.0` exists, python slim base (layer prefix), user not root; no `SECRET_KEY` in `Config.Env` or `docker history`, no `.env` and no `db.sqlite3` in the image's files (`docker create` + `docker export` listing). The check's own container (fresh volume, random `SECRET_KEY`): `/health` 200 within 60 s (migrations ran by themselves); PID 1's command line is gunicorn, not `runserver`; a made-up URL gives a 404 without Django's debug page; persistence: a post created in that container (`manage.py shell -c`) is still there in a **new** container on the same volume. The learner's `blog` container runs, mounts `blog-data` at `/data`, `/` lists the seed posts on `<vm address>:8000` |
| 3.4-compose-stack | hard / 45 | 3.2, 2.2, 2.7 | `~/stack/shop/{Dockerfile,shop.jar}` (3.2's answer), `~/stack/nginx/default.conf` with `proxy_pass http://CHANGE-ME:8080;`, `~/stack/.env` with a random `DB_PASSWORD` | Write `~/stack/compose.yaml` with services `proxy` (nginx), `shop` (built from `./shop`), `db` (postgres), `cache` (redis): only `proxy` publishes a port (80); shop gets `DB_URL`/`DB_USER`/`DB_PASSWORD`/`REDIS_HOST` from the environment and `.env` (password not written in `compose.yaml`); named volume `dbdata`; healthchecks for `db` and `shop`; `depends_on` with `condition: service_healthy`; restart `unless-stopped`; fix the nginx file to use the service name; `docker compose up -d` | containers carry the compose labels of project `stack` with `working_dir` `/home/learner/stack` (containers started by hand with the right names fail, INFO); four services running, `db` and `shop` `healthy`; `docker compose config --format json`: `shop.depends_on.db.condition` = `service_healthy`; only `proxy` has published ports, port 80 on all addresses (5432/6379/8080 not published); `GET <vm address>/api/products` returns the seed products; PostgreSQL really used (`psql` in `db`: `products` ≥ 5 rows, and `pg_stat_activity` has a session from the shop container's address); Redis really used (after two product requests `redis-cli` in `cache` finds a products key); `db` mounts volume `dbdata` at the data path; the password string from `.env` does not appear in `compose.yaml` |
| 3.5-multi-stage-shrink | medium / 40 | 3.2 | `~/shop-src`: shop source (D30) with a random token setup writes to `src/main/resources/static/build-id.txt`; `~/shop-src/Dockerfile.fat` (one stage: Maven image, `COPY . .`, `mvn package`, `CMD java -jar …`) | Build `shop:fat` from `Dockerfile.fat`; write a multi-stage `~/shop-src/Dockerfile` (Maven build stage, JRE runtime stage, only the jar copied) and build `shop:slim`; measure both and write `~/answers/sizes.txt` (`fat=<MB>` and `slim=<MB>`) | `shop:fat` and `shop:slim` exist; `shop:slim` size ≤ 50 % of `shop:fat` and ≤ 400 MB (both numbers fixed by the spike, step 2; size measured as the README teaches, D31); the final image has no build tools (`docker export` listing: no `javac`, no `mvn`/`usr/share/maven`, no `/root/.m2`, no `src/main/java`); the check's own container from `shop:slim` gets health UP and `GET /build-id.txt` returns setup's token (an image made from the released jar fails: INFO "built from the source in ~/shop-src?"); user not root; `sizes.txt` values within ±10 % of the measured sizes |
| 3.6-layer-cache | medium / 30 | 3.3 | `~/blog`: django-blog with a slow Dockerfile (`COPY . .` before `pip install`), no `.dockerignore`, plus ~200 MB of junk the build context should not carry (`.venv/`, `media-archive/`, `.git/`, a local `db.sqlite3`), made by setup | Reorder the Dockerfile (requirements first, then code), add `.dockerignore`; build `blog:fast` | The check copies `~/blog` to a temp folder, builds it twice with `--progress=plain` (second time after appending a comment to a `.py` file): in the second build the `pip install` step is `CACHED` and the code `COPY` is not; the context transferred is < 5 MB ("transferring context" line); the image from the second build contains the changed file; no `.venv`, `media-archive`, `.git`, `db.sqlite3` in the image (export listing); its own container answers `/health`. `blog:fast` exists |
| 3.7-local-registry | medium / 35 | 3.2 | `shop:1.0` already built by setup (3.2's answer) | Run `registry:3` as container `registry` on `127.0.0.1:5000` with volume `registry-data` at `/var/lib/registry`, restart `unless-stopped`; tag and push `localhost:5000/shop:1.0`; delete the local tag and pull it back; read the manifest with `curl` and write `~/answers/layers.txt` (`layers=<count>`, `jar-layer=sha256:…`: the compressed digest of the layer holding `shop.jar`, as the registry lists it) | `registry` running from the pre-pulled image, port bound to `127.0.0.1` only (`0.0.0.0` fails: an open registry without auth), volume `registry-data` at `/var/lib/registry`; registry API (`/v2/_catalog`, `/v2/shop/tags/list`) lists `shop` / `1.0`; the manifest's config digest equals the local `shop:1.0` image ID (an index is followed to this VM's platform); layer count right; `jar-layer` is the layer whose blob contains `shop.jar` (the check reads the blobs; a diff ID from `docker inspect` fails with an INFO explaining compressed vs uncompressed digests) |
| 3.8-fresh-server (B) | boss / 60 | 3.4 | "A new server": setup removes Docker (packages, apt source, key, `docker` group; images stay on disk, D32) and leaves `~/shopstack/` from "the last admin": shop Dockerfile + jar, nginx config, `.env.example`, and a `compose.yaml` with four faults: shop's `DB_URL` points at `localhost`, the nginx upstream port is wrong, Redis is published on `0.0.0.0:6379`, PostgreSQL's volume is mounted at the wrong path (data lost when the container is recreated); the DB password is written in `compose.yaml` | Install Docker Engine from Docker's apt repository (key fingerprint checked, `signed-by`), start it at boot; move the password into `.env` (mode 600); fix the four faults; `docker compose up -d`; the stack must survive `down`/`up` and come back after a reboot | `docker-ce` installed from `download.docker.com` (Ubuntu's `docker.io` or the snap fail, INFO); the apt source uses `signed-by=` with a keyring whose fingerprint is Docker's (`trusted=yes` fails); `docker` and `containerd` enabled and active; project `shopstack`: four services running, `db`/`shop` healthy; products through `<vm address>:80`; only port 80 published; every service has restart `unless-stopped` or `always`; the password is not in `compose.yaml`, `.env` not readable by others; persistence: the check creates an order, runs `docker compose down` (no `-v`) and `up -d --wait`, and the order is still there (trap brings the stack up again if the check stopped it); INFO if `learner` isn't in the `docker` group |

Lab file layout: single-script labs (`setup.sh`, `check.sh`, `solution/solve.sh`). Inputs
(Dockerfiles, compose files, nginx configs, `.dockerignore` for solutions) go in `files/`
(already LF through `.gitattributes`: `labs/**/files/**`). Solve scripts write the learner's files
with heredocs and run the same commands a learner would.

### Checks for Docker work (D31)
Shared rules for every Module 3 check, put in `vm-lib/docker.sh` as helpers so labs don't each
re-invent them:
- **Read state from Docker, not from files.** `docker inspect`, `docker image inspect`,
  `docker compose ls/ps/config --format json`, the registry's HTTP API, all through `jq` (base
  package). Text of the learner's files is read only for "the secret is not written here".
- **Test the image, not only the learner's container.** The check starts its own throwaway
  container from the learner's image (`devlab-check-<lab>-<random>`, no published port, reached at
  its container IP on the default bridge), so a container started by hand with other options
  doesn't decide the result. Removed in the `trap`.
- **Base image by layers.** "Built FROM X" = the first layers of the learner's image equal the
  layers of the pre-pulled X (`RootFS.Layers` prefix). No Dockerfile parsing.
- **Files in an image** by `docker create` + `docker export | tar -t` (works for images without
  a shell: distroless, scratch, jlink'd runtimes).
- **Built from this source**: setup puts a random token into the source the learner must build
  (3.5); a prebuilt artefact doesn't have it.
- **Cache behaviour**: the check rebuilds a temp copy itself and reads `--progress=plain` output
  (3.6), so no answer file can fake it.
- **Size**: one method, fixed in the spike (`docker image inspect -f '{{.Size}}'` vs. what
  `docker image ls` shows under the containerd image store), used by README, TUTORIAL and check.
- **Address**: VM address from `ip -4 addr` (as in Module 2), not `/etc/hosts`.
- **No side effects**: check containers, images (`devlab-check-*`), temp folders and BuildKit
  cache entries it creates are removed; a check clicked twice gives the same result. Only 3.8's
  check stops the learner's stack (`down`/`up`), and its trap brings it back.
- The learner has `sudo` and the `docker` group, so answers can't be hidden from a determined
  learner (§6.4); that is fine for self-study.

### VMs and host resources (D26)
| VM | Used by | Size | Per-VM cloud-init |
|---|---|---|---|
| `docker` | 3.1–3.8 | fixed `{ cpus: 2, memory: 2G, disk: 20G }` on both profiles | `docker-cloud-init.yaml`: Docker Engine (D27) + pre-pulled images (D28) |

One VM per lab, so Module 3 needs **less** memory than Module 2's 3-VM labs (about 2 GB vs 3 GB on
lite). 1 GB is not enough: 3.4/3.8 run shop (JVM RSS ~300 MB, measured in M6) + PostgreSQL +
Redis + nginx + dockerd/containerd (~150 MB) next to the OS (~280 MB of 896 MB on a lite VM), and
3.5 runs a Maven build. 2 CPUs because Maven and pip builds on 1 vCPU are slow enough to hurt
the lessons. Start says "This lab uses 1 VM: docker (about 2 GB of memory)" (E2 from M6 works
as is).

Disk: base Ubuntu ~2.5 GB, Docker packages ~0.4 GB, pre-pulled images ~2 GB (the containerd image
store keeps compressed and unpacked copies), learner builds up to ~2 GB (3.5's fat image, BuildKit
cache with Maven's repository). 20 GB virtual disk; expected 6–9 GB used on the host plus the
`clean` snapshot (spike measures). With Module 1 + 2 VMs still present (~20 GB) a learner hits
doctor's 30 GB minimum: the README says to delete earlier modules' VMs first (Settings → delete
all devlab VMs). Reset restores `clean`: learner images, containers, volumes and build cache go
away, the pre-pulled base images stay.

### Docker Engine in the VM (D27)
`vm-lib/docker.sh` (new, copied to every VM like the other helpers):
- `devlab_docker_repo`: downloads `https://download.docker.com/linux/ubuntu/gpg` to
  `/etc/apt/keyrings/docker.asc`, **checks its fingerprint** (`9DC8 5822 9FC7 DD38 854A E2D8 8D81
  803C 0EBF CD88`) and refuses a different key, writes `/etc/apt/sources.list.d/docker.sources`
  (deb822, `Signed-By:`, `noble stable`, the VM's architecture).
- `devlab_docker_install`: `apt-get install` of exact pinned versions of `docker-ce`,
  `docker-ce-cli`, `containerd.io`, `docker-buildx-plugin`, `docker-compose-plugin`
  (`DEVLAB_DOCKER_VERSION`, the newest stable at spike time), retries like `devlab_apt_cache`;
  enables `docker` and `containerd`; adds `learner` to `docker`. The `.deb` files stay in apt's
  cache (`90devlab-keep-debs`, D21), so 3.8's reinstall is fast.
- `devlab_docker_pull <name:tag> <sha256 index digest>`: pulls `name@digest` from Docker Hub,
  falls back to `public.ecr.aws/docker/library/name@digest` (Docker Official Images are mirrored
  there by Docker), tags it `name:tag` and removes the extra names. Pulling **by digest** means
  the content is the pinned one whichever registry served it.
- `devlab_docker_images`: the pinned list (one place to bump).
- `devlab_docker_reset`: for setup scripts: removes all containers, volumes, user networks,
  images that are not in the pinned list, the build cache; pulls a pinned image again if the
  learner deleted it. Makes every setup idempotent without a snapshot restore.
- check helpers: `devlab_image_has_base`, `devlab_image_files`, `devlab_check_container` (run +
  wait + address), cleanup registration for the trap.

All from official sources (Docker's apt repo, Docker Official Images); devlab redistributes
nothing and puts no credentials into the VM.

### Images (D28)
Pinned by multi-arch index digest (works on amd64 and arm64), pre-pulled during cloud-init, so
they are part of `clean` and no lab Start/Reset pulls them again. Tags below are the intended
lines; exact tags and digests are chosen in step 2.

| Local tag | Used by | Approx. download (amd64) |
|---|---|---|
| `alpine:3` (pinned minor) | 3.1 (`legacy-app`), check helper containers | 4 MB |
| `nginx:<stable>-alpine` | 3.1, 3.4, 3.8 | 20 MB |
| `eclipse-temurin:21-jre-noble` | 3.2, 3.4, 3.5 runtime, 3.7, 3.8 | 90 MB |
| `maven:3.9-eclipse-temurin-21-noble` | 3.5 build stage | 200 MB |
| `python:3.13-slim` | 3.3, 3.6 | 45 MB |
| `postgres:17-alpine` | 3.4, 3.8 | 110 MB |
| `redis:8-alpine` | 3.4, 3.8 | 25 MB |
| `registry:3` | 3.7 | 10 MB |

About 0.5 GB to download once per VM creation, ~8 pulls. Java 21 to match the shop (D12).
PostgreSQL 17 rather than 18: the 18 image moved its data directory (`/var/lib/postgresql`),
while almost every guide a learner finds still mounts `/var/lib/postgresql/data`.

Spike must confirm that `docker build` with `FROM <pre-pulled tag>` and `docker compose up` use
the local image **without** network access to the registries (builds with BuildKit's default
`docker` driver should not pull a local image unless `--pull` is given). If not, the given
Dockerfiles and compose files pin `@sha256:` digests and the README explains why.

### Demo apps (D29, D30)
- **`apps/django-blog`** (new, tiny): Django 5.2 LTS, one app `blog` with one model `Post`
  (`title`, `slug`, `body`, `created`), list and detail views with plain templates, the admin, a
  `/health` view (checks the database), a data migration with three seed posts. Settings only from
  the environment: `SECRET_KEY` (required: missing → clear error at start), `DEBUG` (default off),
  `ALLOWED_HOSTS` (default `*` with a comment: lab VMs only), `DATA_DIR` (SQLite file location,
  default `./data`). `requirements.txt`: Django, asgiref, sqlparse, gunicorn, pinned with
  `--hash`. Tests: Django's test runner (views, health, settings from env), in `build.yml` like
  py-hello. No Dockerfile in the repo (writing it is lab 3.3); the solutions hold one.
- **`apps-v0.3.0`** (`apps-release.yml`): adds `django-blog.tar.gz` (source, deterministic tar
  as for py-hello) and `shop-src.tar.gz` (`apps/shop/pom.xml` + `src/main`; no tests, so the build
  stage doesn't compile Testcontainers tests). Module 3 helpers in `vm-lib/apps.sh` pin both with
  SHA-256 (D4). Module 1/2 pins stay as they are.
- **shop.jar**: 3.2/3.4/3.7/3.8 use the existing `apps-v0.1.0` jar (already pinned in
  `vm-lib/shop.sh`); a new `devlab_fetch_shop_jar <dest>` fetches it without installing Java
  (today `devlab_install_shop` always installs Java and creates a `shop` user).
- **Builds inside containers** use Maven Central (3.5) and PyPI (3.3, 3.6) at build time: the
  official sources, inside containers, never on the host. This extends D22 ("no PyPI inside VMs"
  for Module 2) for Module 3 only, where `pip install` in a Dockerfile is the lesson.

### Engine / app changes found while designing
None planned. The lab format, `VmProvider`, URLs and CLI stay as they are; explicit VM sizes
already work (`VmSize` + `VmCatalog`), and labs-e2e picks up module 3 by itself (course.yaml +
`labs-e2e-modules.py`; the "Free runner disk" step already runs for every module but 1).

One conditional change, decided by the spike numbers:
- **E1 — first boot of `docker` on slow links.** cloud-init installs Docker and pulls ~0.5 GB.
  `MultipassProvider.LAUNCH` and `DefaultLabEngine.CLOUD_INIT_TIMEOUT` are 20 minutes each, and
  the Start log shows nothing but Multipass's wait while it runs. If the spike's throttled-link
  run (20 Mbit/s) needs more than ~12 minutes, raise both to 30 minutes and log a line before the
  wait ("Installing Docker and downloading images, about N minutes on a slow connection"). Small
  PR with tests (senior-developer).

### CI (D33)
The Module 3 job appears in `labs-e2e` as soon as `labs/03-docker` has labs. Estimate: VM
creation 6–8 min (Docker + images), 8 labs at 3–6 min each (3.5's Maven build in solve and check
is the longest, ~5 min cold) → 45–70 min, inside the 120-minute limit. Pulls: ~8 per job (one VM
creation; Reset restores `clean`, no re-pull). GitHub's docs say Docker Hub doesn't rate-limit
public pulls from GitHub-hosted runners; even without that, 8 pulls are far below the anonymous
100 per 6 hours, and the ECR Public fallback covers a 429. No Docker Hub login in CI or VMs.
Maven Central and PyPI are used by 3.3/3.5/3.6 builds. No workflow change expected; step 2
confirms with a one-off run.

## Files
- create: `labs/03-docker/3.1-run-containers/` … `3.8-fresh-server/` — 8 labs (`lab.yaml`,
  `README.md`, `TUTORIAL.md`, `hints/1–3.md`, `setup.sh`, `check.sh`, `solution/solve.sh`,
  `files/` where needed)
- create: `vms/docker.yaml` — VM definition, fixed size (D26)
- create: `vms/docker-cloud-init.yaml` — Docker install + image pre-pull (D27, D28); the name
  contains `cloud-init` so `devlab lint` doesn't read it as a VM definition
- create: `vm-lib/docker.sh` — install, pull, reset and check helpers
- create: `apps/django-blog/` — Django project, tests, pinned `requirements.txt` (D29)
- change: `vm-lib/apps.sh` — `apps-v0.3.0` pins: django-blog and shop source tarballs
- change: `vm-lib/shop.sh` — `devlab_fetch_shop_jar` (jar only, no Java)
- change: `.github/workflows/apps-release.yml` — `django-blog.tar.gz`, `shop-src.tar.gz`
- change: `.github/workflows/build.yml` — django-blog tests
- change: `labs/course.yaml` — module 3 (in step 4)
- change (only if E1 is needed): `devlab-core/.../vm/MultipassProvider.java`,
  `devlab-core/.../engine/DefaultLabEngine.java` (+ tests)
- change: `project.md` — §7.4 (docker VM), §11 (django-blog), §13 (Module 3 table), §14 (M7),
  §17 (D26–D33)
- change: `README.md` — Module 3, hardware (one 2 GB VM; ~10 GB more disk, delete old VMs), v0.3
- change: `pom.xml` files — version 0.3.0 at release

## Steps (one PR each, in order)
1. **project.md** (architect): §13 Module 3 table from this plan, §17 D26–D33 as decided, §7.4,
   §11, §14 M7. *Done when:* owner approved; docs-only PR merged.
2. **`docker` VM + Docker + spike** (lab-author; security-reviewer for `vm-lib/docker.sh`: key
   download, fingerprint, digests, nothing from Docker Hub without a digest). `vms/docker.yaml`,
   `vms/docker-cloud-init.yaml`, `vm-lib/docker.sh`. Spike with a temporary lab
   (`labs/03-docker/3.0-spike`, removed before the commit, as M6's `2.0-spike`), run by
   `LabCycleVmTest` on Windows/HCS and in a one-off labs-e2e run (QEMU/KVM). Record in this plan:
   - Docker version pinned; storage (`docker info`: containerd image store or overlay2); cloud-init
     time and download size, also on a 20 Mbit/s throttled link (decides E1);
   - images present after Reset (part of `clean`); `docker system df` and `df -h /`; host disk file
     size after creation and after a 3.5-style build (HCS and QEMU);
   - offline: with outbound traffic to the registries blocked, `docker run`, `docker build FROM
     <pre-pulled tag>` and `docker compose up` work and pull nothing;
   - each pinned index digest is the same on Docker Hub and ECR Public (else pin both);
   - a Maven multi-stage build of the shop source: cold time, data downloaded, peak memory; sizes
     of a fat and a slim image by `docker image inspect .Size`, `docker image ls` and `docker save
     | wc -c` → the size method and the 3.5 thresholds (D31);
   - a pip install of Django 5.2 + gunicorn in `python:3.13-slim`: time;
   - memory: shop + PostgreSQL + Redis + nginx under Compose in the 2 GB VM (`free -m`, `docker
     stats`), and once in a 1 GB VM to confirm D26;
   - does `eclipse-temurin:21-jre-noble` have `curl` or `wget` (for shop's Compose healthcheck)?
   - default build attestations under the containerd store, and what a push to `registry:3`
     produces (image index or single manifest) → 3.7's check;
   - 3.8's path: `apt-get remove` of the Docker packages, repo and key removed → learner-style
     reinstall from the official repo with the cached debs → the pre-pulled images are still
     there; time;
   - Docker's bridge subnets don't overlap the Multipass network (HCS and QEMU).
   *Done when:* the VM launches with `cloud-init status: done` on HCS and in CI; lint green;
   results written down. **Stop and re-open the decision** if offline builds pull anyway (D28),
   the 2 GB VM is under memory pressure with the stack (D26), or the 3.8 reinstall loses the
   images (D32).
3. **Apps `apps-v0.3.0`** (senior-developer + release-engineer): `apps/django-blog` + tests in
   `build.yml`; the two tarballs in `apps-release.yml`; pins in `vm-lib/apps.sh`;
   `devlab_fetch_shop_jar`. *Done when:* release published with `SHA256SUMS`; Django tests green;
   on a real `docker` VM the helpers fetch both tarballs (SHA-256 verified, kept on a second call),
   3.3's solution Dockerfile builds `blog:1.0` and `/health` answers, and a multi-stage build of
   `shop-src` answers health.
4. **Labs 3.1, 3.2** + `course.yaml` module 3 (lab-author).
5. **Labs 3.3, 3.4** (lab-author).
6. **Labs 3.5, 3.6** (lab-author).
7. **Labs 3.7, 3.8** (lab-author).
   *Done when (steps 4–7, each):* every lab of the PR passes the real-VM cycle locally and in the
   Module 3 CI job; lint + shellcheck green; TUTORIAL `run` blocks ran on a real `docker` VM as
   `learner`; Check clicked twice after solve gives the same result and leaves no `devlab-check-*`
   containers/images or temp folders; setup run again on a solved VM gives the starting state;
   the wrong solutions listed under Tests fail only their own lines; code-reviewer approved.
   (E1, if the spike calls for it, is a small PR between steps 3 and 4.)
8. **Release v0.3** (release-engineer): version 0.3.0, README (Module 3, hardware, disk advice),
   release notes (macOS/Linux CI-only as in D25 unless a machine is available), packaged app on
   Windows runs 3.4 and 3.8 by hand, release security review, tag `v0.3.0`. *Done when:*
   `release.yml` published installers + `SHA256SUMS`, smoke tests green, nightly labs-e2e green
   for all three modules.

## Tests

**Helpers and apps (steps 2–3)**
- `vm-lib/docker.sh` on a real VM: a key with a different fingerprint is refused (repo not
  written, non-zero exit); install with the pinned version; `devlab_docker_pull` with a wrong
  digest fails and leaves no tag; with Docker Hub blocked (iptables REJECT for its addresses) the
  ECR Public fallback pulls the same digest; `devlab_docker_reset` after a learner-like mess
  (containers, volumes, a network, a deleted base image, a retagged base image) gives back exactly
  the pinned image list and nothing else.
- django-blog (Django test runner): `/` lists the 3 seed posts; detail by slug; `/health` 200 and
  503 when the database file is unreadable; missing `SECRET_KEY` stops the start with a clear
  message; `DEBUG` unset → off; `DATA_DIR` decides the SQLite path.
- Release: `django-blog.tar.gz` and `shop-src.tar.gz` are byte-identical when built twice from
  the same commit (deterministic tar), `SHA256SUMS` matches.

**Content (steps 4–7)**
- `LabCycleVmTest` over every Module 3 lab, locally (HCS) and in CI.
- Each solve script is the minimal correct answer.
- Check twice after solve → same result; setup twice → starting state.
- Wrong solutions, each must fail only its own line(s):
  - 3.1: bind mount instead of the `site` volume; no memory limit; `-p 127.0.0.1:8080:80`
    (doesn't answer on the VM address); `legacy-app` left running; a wrong token.
  - 3.2: JDK base; shell-form `ENTRYPOINT` (stop takes 10 s, exit 137); no `USER`; image right
    but the learner's `shop` container not running.
  - 3.3: `ENV SECRET_KEY=…` in the Dockerfile; `COPY . .` without `.dockerignore` (`.env` and
    `db.sqlite3` in the image); `CMD runserver`; no `migrate` at start (fresh volume → health
    fails); `DATA_DIR` not on the volume (post lost in the new container); `DEBUG=True` default.
  - 3.4: `db` publishes 5432; the password written in `compose.yaml`; no healthchecks; plain
    `depends_on` list; `DB_URL` with `localhost`; containers started with `docker run` under the
    right names; anonymous volume for `db`; no `REDIS_HOST` (Redis line).
  - 3.5: released jar copied into a JRE image (token line); single stage (size + build-tools
    lines); JDK runtime (`javac` line); wrong numbers in `sizes.txt`.
  - 3.6: only `.dockerignore` added (cache line); only reordered (context-size + image-files
    lines); `COPY . .` first with a pip cache mount (cache line).
  - 3.7: registry on `0.0.0.0:5000`; no volume; `shop:1.0` rebuilt after the push (config
    digest line); the diff ID from `docker inspect` as `jar-layer` (layer line + INFO).
  - 3.8: Ubuntu's `docker.io`; repo with `trusted=yes`; one fault left (each of the four, one at
    a time); Redis still on `0.0.0.0:6379`; password still in `compose.yaml`; `.env` mode 644;
    `docker` disabled at boot.
- 3.8 lock-out safety: Docker's iptables rules never touch port 22; a learner's `ufw` change
  locking devlab out still gives M6's E1 message.

## Decisions (approved 2026-12-10)

| # | Topic | Options and trade-offs | Recommendation |
|---|---|---|---|
| D26 | Module 3 VMs and size | (a) **one `docker` VM, fixed 2 CPU / 2 GB / 20 GB** on both profiles: the Compose stack and a Maven build fit; 2 GB on lite is still less than Module 2's 3 GB worst case. (b) `size: standard` (1 GB on lite): no special case, but shop + PostgreSQL + Redis + nginx + dockerd don't fit in 896 MB and Maven would OOM. (c) two VMs (`docker` + a second for 3.7/3.8): pushing to a registry on another host teaches `insecure-registries`/TLS and a "real" fresh server, but +2 GB and multi-VM checks. | **(a)**. Revisit (c) only if a later module needs a second Docker host. |
| D27 | Installing Docker Engine | (a) **Docker's apt repo (fingerprint-checked key, deb822 `Signed-By`), exact pinned versions, installed by cloud-init** so it is in `clean`; debs kept in the apt cache; `learner` in the `docker` group (root-equivalent, but `learner` already has passwordless sudo). Labs 3.1–3.7 start ready; 3.8 removes it and the learner installs it. (b) learner installs in 3.1 and every later setup installs from the cached debs (D21 style): "install" taught early, but +30–60 s per Start/Reset and no pre-pulled images without a daemon in `clean`. (c) Ubuntu's `docker.io`: in the archive, but not what Docker's docs teach, older and lags on Compose/Buildx. | **(a)**. Bump `DEVLAB_DOCKER_VERSION` by PR, not automatically. |
| D28 | Base images and rate limits | (a) **pin each image by index digest in `vm-lib/docker.sh`, pre-pull in cloud-init (part of `clean`), Docker Hub first, ECR Public (`public.ecr.aws/docker/library`) as fallback for the same digest**; no credentials. ~8 pulls once per VM. (b) pull at lab setup: always current, but Docker Hub's anonymous limit (100 pulls / 6 h per IP, shared by a school's NAT) and ~0.5 GB at every Start/Reset. (c) mirror the images to our GHCR: fast, no limits, but devlab would redistribute third-party binaries (§4 forbids it) and carry their licences. | **(a)**. If the spike shows builds pull despite local images, the given files pin `@sha256:`. |
| D29 | `apps/django-blog` | (a) **Django 5.2 LTS, one model, SQLite in `DATA_DIR`**, gunicorn, env-only settings, `/health`, hash-pinned requirements; source tarball in `apps-v0.3.0` with SHA-256. Smallest; the SQLite file teaches volumes. (b) PostgreSQL via `DATABASE_URL`: needs psycopg and a DB container already in 3.3, overlapping 3.4. (c) both, like shop's D11: more code and tests for no Module 3 lesson. | **(a)**; add (c) later only if Module 4/7 need it. PyPI is used inside container builds in Module 3 (extends D22). |
| D30 | Shop source and builds in the VM | (a) **3.2/3.4/3.7/3.8 package the released `shop.jar` (apps-v0.1.0); 3.5 builds `shop-src.tar.gz` with Maven in a build stage (Maven Central at build time); 3.6 uses django-blog (pip)**. Only one lab pays a Maven build; each app gets a "real" build lesson. (b) everything from source with Maven: realistic, but 2–5 min and Maven Central downloads at every Start/Reset/Check of four labs, and CI time doubles. (c) 3.5 on go-hello (golang → scratch): dramatic, offline once pulled, but +~850 MB golang image and the shop is never built from source. | **(a)**. |
| D31 | How checks prove Docker work | (a) **read Docker's own state (`inspect`, compose JSON, registry API), test the image with the check's own throwaway container, base image by layer prefix, file lists by `docker export`, a setup token for "built from this source", the check rebuilds for cache tests, one size method fixed by the spike**; file text only for "secret not written here". (b) parse Dockerfiles/compose files: simple, but many valid styles and easy to satisfy without working. (c) only probe the learner's running containers: accepts containers started by hand that don't match the files. | **(a)**. |
| D32 | 3.8 "fresh server" | (a) **setup removes the Docker packages, repo, key and group (`apt-get remove`; image data and cached debs stay)**; the learner installs Docker and fixes a broken stack; the README says the base images are already on disk. No extra VM, no Hub pulls. (b) a second VM without Docker: truly fresh, but every attempt pulls ~0.5 GB from Docker Hub (limits, time) and +1 VM. (c) "offline server": images as a `docker save` tarball that the learner `docker load`s: teaches `load`, +~1 GB disk and a step unrelated to the boss. | **(a)**. |
| D33 | Module 3 in labs-e2e | (a) **the existing per-module matrix (D23), anonymous pulls, no Docker Hub login**; the ECR fallback covers a 429. (b) Docker Hub login from a CI secret: no limits, but fork PRs can't read secrets and a token inside a VM can leak through lab output. | **(a)**. Split Module 3 only if its job passes 60 min. |

Smaller choices made in this plan (approve with it): VM name `docker` (as §2); PostgreSQL 17
(alpine) not 18; Java 21 images (D12); Python 3.13; alpine variants for nginx/PostgreSQL/Redis to
save disk; registry bound to `127.0.0.1` in 3.7; check containers named `devlab-check-*`; no
GHCR shop image in M7 (`shop-image.yml` waits for Module 4).

## Risks / open questions
- **Docker 29's containerd image store** (default for new installs): more disk (compressed +
  unpacked), `docker image ls` shows different size columns than older guides, and builds may add
  provenance attestations so a push creates an image index. Affects 3.5's size method and 3.7's
  manifest reading; the spike fixes both. Fallback: switch the VM to the overlay2 store in
  `daemon.json` (deprecated by Docker, so only if needed).
- **Builds that pull anyway**: if BuildKit resolves `FROM` tags against the registry although
  the image is local, every build costs a Hub request and may get a newer digest. Mitigation in
  D28 (digest-pinned `FROM` in the given files); learners' own `FROM` lines still resolve
  online, which the README mentions.
- **Maven and PyPI availability**: 3.3, 3.5 and 3.6 need Maven Central / PyPI during builds (in
  lessons and in CI). A slow or blocked network makes those labs slow; no mirror proposed.
- **First VM creation time**: Docker + ~0.5 GB of images on a slow home connection could approach
  the 20-minute launch/cloud-init limits; E1 covers it if the spike measures it.
- **Disk on the host**: Module 3 adds 6–9 GB (measured in step 2); with Modules 1 and 2 still
  present a learner reaches doctor's 30 GB minimum. README advice only; no doctor change proposed.
- **IP changes after a host reboot**: Docker publishes ports on all addresses, so links keep
  working; the checks read the current address. Nothing in Module 3 stores a VM address.
- **ufw and Docker**: published ports bypass ufw (Docker writes its own iptables rules). Not a
  check problem, but a real-world pitfall the 3.1/3.8 tutorials should mention (3.8's Redis
  fault).
- **arm64 (Apple Silicon)**: images are multi-arch and Docker's repo has arm64 debs, but no arm64
  machine is available (as D25); CI covers amd64 only.
- **Pinned images age**: digests pinned in December get CVEs over time. Acceptable for throwaway
  lab VMs; refresh at each module release, not automatically.

Found in the repo that complicates Module 3 (no blockers):
- `vm-lib/shop.sh` has no "jar only" helper: `devlab_install_shop` always installs Java and a
  `shop` user (fixed by `devlab_fetch_shop_jar`, step 3).
- `apps/shop` has no Maven wrapper of its own and its POM binds Spotless and Testcontainers test
  dependencies; the source tarball ships `pom.xml` + `src/main` and builds with `-DskipTests`
  in the Maven image (download size measured in step 2).
- shop's `/actuator/health` doesn't show components (`show-components` is off) and Redis is in
  the overall health only when `REDIS_HOST` is set; 3.4/3.8 prove PostgreSQL and Redis use from
  the database and Redis side instead.
- project.md §5/§12.2 list `shop-image.yml` (GHCR), which doesn't exist yet; Module 3 doesn't
  need it (learners build images), Module 4 will.
- `apps-release.yml` rebuilds every artifact on each `apps-v*` tag; `apps-v0.3.0` will contain a
  new `shop.jar` with a different SHA-256 (the jar isn't reproducible). Module 3 keeps using the
  `apps-v0.1.0` jar, so there is a single shop.jar pin.
