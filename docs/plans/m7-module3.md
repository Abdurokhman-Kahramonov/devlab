# Plan: M7 — Module 3 "Docker" → v0.3

Status: **approved** (2026-12-10): the owner took D26–D33 and the smaller choices as recommended.
Step 1 wrote them into project.md (§7.4, §11, §13, §14, §17).
**Done (2026-12-12):** v0.3.0 released (steps 1–8 below; follow-ups at the end of step 8).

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
| 3.4-compose-stack | hard / 45 | 3.2, 2.2, 2.7 | `~/stack/shop/{Dockerfile,shop.jar}` (3.2's answer), `~/stack/nginx/default.conf` with `proxy_pass http://CHANGE-ME:8080;`, `~/stack/.env` with a random `DB_PASSWORD` | Write `~/stack/compose.yaml` with services `proxy` (nginx), `shop` (built from `./shop`), `db` (postgres), `cache` (redis): only `proxy` publishes a port (80); shop gets `DB_URL`/`DB_USER`/`DB_PASSWORD`/`REDIS_HOST` from the environment and `.env` (password not written in `compose.yaml`); named volume `dbdata`; healthchecks for `db` and `shop`; `depends_on` with `condition: service_healthy`; restart `unless-stopped`; fix the nginx file to use the service name; `docker compose up -d` | containers carry the compose labels of project `stack` with `working_dir` `/home/learner/stack` (containers started by hand with the right names fail, INFO); four services running, `db` and `shop` `healthy`; `docker compose config --format json`: `shop.depends_on.db.condition` = `service_healthy`; only `proxy` has published ports, port 80 on all addresses (5432/6379/8080 not published); `GET <vm address>/api/products` returns the seed products; PostgreSQL really used (`psql` in `db`: `products` ≥ 5 rows, and `pg_stat_activity` has a session from the shop container's address); Redis really used (after two single-product requests, `/api/products/<id>`, `redis-cli` in `cache` finds `products::<id>` keys; only single products are cached, for 60 s; spike, step 2); `db` mounts volume `dbdata` at the data path; the password string from `.env` does not appear in `compose.yaml` |
| 3.5-multi-stage-shrink | medium / 40 | 3.2 | `~/shop-src`: shop source (D30) with a random token setup writes to `src/main/resources/static/build-id.txt`; `~/shop-src/Dockerfile.fat` (one stage: Maven image, `COPY . .`, `mvn package`, `CMD java -jar …`) | Build `shop:fat` from `Dockerfile.fat`; write a multi-stage `~/shop-src/Dockerfile` (Maven build stage, JRE runtime stage, only the jar copied) and build `shop:slim`; measure both and write `~/answers/sizes.txt` (`fat=<MB>` and `slim=<MB>`) | `shop:fat` and `shop:slim` exist; `shop:slim` size ≤ 50 % of `shop:fat` and ≤ 250 MB, size = the compressed "CONTENT SIZE" that `docker image ls` shows, measured by the check as `docker save \| wc -c` (spike, step 2: slim 168 MB, fat 432 MB; D31); the final image has no build tools (`docker export` listing: no `javac`, no `mvn`/`usr/share/maven`, no `/root/.m2`, no `src/main/java`); the check's own container from `shop:slim` gets health UP and `GET /build-id.txt` returns setup's token (an image made from the released jar fails: INFO "built from the source in ~/shop-src?"); user not root; `sizes.txt` values within ±10 % of the measured sizes |
| 3.6-layer-cache | medium / 30 | 3.3 | `~/blog`: django-blog with a slow Dockerfile (`COPY . .` before `pip install`), no `.dockerignore`, plus ~200 MB of junk the build context should not carry (`.venv/`, `media-archive/`, `.git/`, a local `db.sqlite3`), made by setup | Reorder the Dockerfile (requirements first, then code), add `.dockerignore`; build `blog:fast` | The check copies `~/blog` to a temp folder, builds it twice with `--progress=plain` (second time after appending a comment to a `.py` file): in the second build every `pip install` step is `CACHED`, and the image of that build contains the changed file (so the code `COPY` ran again); the context transferred is < 5 MB ("transferring context" line); no `.venv`, `media-archive`, `.git`, `db.sqlite3` in the image (export listing); its own container answers `/health`. `blog:fast` exists |
| 3.7-local-registry | medium / 35 | 3.2 | `shop:1.0` already built by setup (3.2's answer) | Run `registry:3` as container `registry` on `127.0.0.1:5000` with volume `registry-data` at `/var/lib/registry`, restart `unless-stopped`; tag and push `localhost:5000/shop:1.0`; delete the local tag and pull it back; read the manifest with `curl` and write `~/answers/layers.txt` (`layers=<count>`, `jar-layer=sha256:…`: the compressed digest of the layer holding `shop.jar`, as the registry lists it) | `registry` running from the pre-pulled image, port bound to `127.0.0.1` only (`0.0.0.0` fails: an open registry without auth), volume `registry-data` at `/var/lib/registry`; registry API (`/v2/_catalog`, `/v2/shop/tags/list`) lists `shop` / `1.0`; the registry's digest for `shop:1.0` equals the local `shop:1.0` image ID (under the containerd image store both are the digest of an image index: platform manifest + attestation manifest; spike, step 2); the index is followed to this VM's platform for the layers; layer count right; `jar-layer` is the layer whose blob contains `shop.jar` (the check reads the blobs; a diff ID from `docker inspect` fails with an INFO explaining compressed vs uncompressed digests) |
| 3.8-fresh-server (B) | boss / 60 | 3.4 | "A new server": setup removes Docker (`apt-get purge` of the packages, apt source, key, `docker` group; images and cached debs stay on disk, D32; a plain `remove` breaks the learner's reinstall, see the spike) and leaves `~/shopstack/` from "the last admin": shop Dockerfile + jar, nginx config, `.env.example`, and a `compose.yaml` with four faults: shop's `DB_URL` points at `localhost`, the nginx upstream port is wrong, Redis is published on `0.0.0.0:6379`, PostgreSQL's volume is mounted at the wrong path (data lost when the container is recreated); the DB password is written in `compose.yaml` | Install Docker Engine from Docker's apt repository (key fingerprint checked, `signed-by` / `Signed-By:`), start it at boot; move the password into `.env` (mode 600); fix the four faults; `docker compose up -d`; the stack must survive `down`/`up` and come back after a reboot | `docker-ce` installed from `download.docker.com` (Ubuntu's `docker.io` or the snap fail, INFO); the apt source (one-line `.list` with `signed-by=` or deb822 `.sources` with `Signed-By:`, both accepted) points at a keyring whose fingerprint is Docker's; `trusted=yes` or `Trusted: yes` fails; `docker` and `containerd` enabled and active; project `shopstack`: four services running, `db`/`shop` healthy; products through `<vm address>:80`; only port 80 published; every service has restart `unless-stopped` or `always`; the password is not in `compose.yaml`, `.env` not readable by others; persistence: the check creates an order, runs `docker compose down` (no `-v`) and `up -d --wait`, and the order is still there (trap brings the stack up again if the check stopped it); INFO if `learner` isn't in the `docker` group |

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
- **Size**: one method, fixed in the spike: the compressed size, `docker save <image> | wc -c`,
  which is the CONTENT SIZE column of `docker image ls` under the containerd image store (not
  `.Size`, which is unpacked + compressed). Used by README, TUTORIAL and check (D31).
- **Address**: VM address from the interface with the default route (`devlab_vm_address`, as
  Module 2 reads `ip -4 addr`), not `/etc/hosts`.
- **No side effects**: check containers (with their anonymous volumes), volumes, images
  (`devlab-check-*`) and temp folders it creates are removed, at the start of the check (left by
  an interrupted one) and at exit; a check clicked twice gives the same result. Build cache is
  the exception: BuildKit keys it by content, so 3.6's check build of a temp copy of the
  learner's files adds the same entries the learner's own build would; pruning it would throw
  away the learner's cache, so it is left (`docker builder prune` can't select one build's
  entries). Only 3.8's check stops the learner's stack (`down`/`up`), and its trap brings it back.
- The learner has `sudo` and the `docker` group, so answers can't be hidden from a determined
  learner (§6.4); that is fine for self-study.

### VMs and host resources (D26)
| VM | Used by | Size | Per-VM cloud-init |
|---|---|---|---|
| `docker` | 3.1–3.8 | fixed `{ cpus: 2, memory: 2G, disk: 20G }` on both profiles | `docker-cloud-init.yaml`: Docker Engine (D27) + pre-pulled images and the released `shop.jar` (D28) |

One VM per lab, so Module 3 needs **less** memory than Module 2's 3-VM labs (about 2 GB vs 3 GB on
lite). 1 GB is not enough: 3.4/3.8 run shop (JVM RSS ~300 MB, measured in M6) + PostgreSQL +
Redis + nginx + dockerd/containerd (~150 MB) next to the OS (~280 MB of 896 MB on a lite VM), and
3.5 runs a Maven build. 2 CPUs because Maven and pip builds on 1 vCPU are slow enough to hurt
the lessons. Start says "This lab uses 1 VM: docker (about 2 GB of memory)" (E2 from M6 works
as is).

Disk: base Ubuntu ~2.5 GB, Docker packages ~0.4 GB, pre-pulled images ~2 GB (the containerd image
store keeps compressed and unpacked copies), learner builds up to ~2 GB (3.5's fat image, BuildKit
cache with Maven's repository). 20 GB virtual disk; on the host (HCS) 6.3 GB after creation
(`clean` snapshot included) and 8.2 GB after a 3.5-style build, measured in step 2. With Module 1 + 2 VMs still present (~20 GB) a learner hits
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
  there by Docker), tags it `name:tag` and removes the extra name (`ctr -n moby images rm`, which
  removes only that name). Pulling **by digest** means the content is the pinned one whichever
  registry served it. A pull that crawls (< 5 MB in 60 s while it still has downloads open) is
  stopped and the other registry is tried, and later pulls in the same run start there.
- `devlab_docker_images`: the pinned list (one place to bump); `devlab_docker_pull_all`.
- `devlab_docker_reset`: for setup scripts: removes all containers, volumes, user networks,
  every image name that isn't a pinned tag on its pinned digest, the build cache; puts a pinned
  tag back or pulls it again if the learner moved or deleted it. Each removal is allowed to fail;
  at the end it pulls the pinned set again and returns 1 only if the image list isn't exactly
  the pinned tags on their digests. Makes every setup idempotent without a snapshot restore.
- check helpers: `devlab_check_trap` (cleanup at the start and on exit; replaces any EXIT trap,
  so a lab with its own cleanup calls `devlab_check_cleanup` from its own trap),
  `devlab_check_name`, `devlab_check_container` (`docker run -d --pull=never` with the check
  label), `devlab_check_volume`, `devlab_check_tmpdir`, `devlab_container_ip` (default bridge),
  `devlab_wait_http`, `devlab_vm_address`, `devlab_image_has_base`, `devlab_image_files` and
  `devlab_image_contains`/`devlab_image_lacks` (list read in full first, so "has no `javac`"
  can't pass when the listing fails). Checks never pull: a missing image is a FAIL, not a
  download.

All from official sources (Docker's apt repo, Docker Official Images); devlab redistributes
nothing and puts no credentials into the VM.

### Images (D28)
Pinned by multi-arch index digest (works on amd64 and arm64), pre-pulled during cloud-init, so
they are part of `clean` and no lab Start/Reset pulls them again. Tags and digests chosen in step 2
(2026-12-10, `DEVLAB_DOCKER_IMAGES` in `vm-lib/docker.sh`); sizes as `docker image ls` shows them
on amd64 (download = CONTENT SIZE).

| Local tag | Version inside | Used by | Download | On disk |
|---|---|---|---|---|
| `alpine:3.25` | Alpine 3.25.0 | 3.1 (`legacy-app`), check helper containers | 4 MB | 13 MB |
| `nginx:1.30-alpine` | nginx 1.30.9 (stable) | 3.1, 3.4, 3.8 | 29 MB | 102 MB |
| `eclipse-temurin:21-jre-noble` | Temurin 21.0.13.1 (has `curl`) | 3.2, 3.4, 3.5 runtime, 3.7, 3.8 | 106 MB | 415 MB |
| `maven:3.9-eclipse-temurin-21-noble` | Maven 3.9.16 | 3.5 build stage | 250 MB | 814 MB |
| `python:3.13-slim` | Python 3.13.18, Debian 13 | 3.3, 3.6 | 45 MB | 178 MB |
| `postgres:17-alpine` | PostgreSQL 17.12 | 3.4, 3.8 | 121 MB | 439 MB |
| `redis:8-alpine` | Redis 8.12.2 | 3.4, 3.8 | 46 MB | 183 MB |
| `registry:3` | distribution 3.1.4 | 3.7 | 17 MB | 71 MB |

About 0.62 GB of images plus 94 MB of Docker packages to download once per VM creation (~0.7 GB;
the plan guessed 0.5 GB); 8 pulls. Java 21 to match the shop (D12).
PostgreSQL 17 rather than 18: the 18 image moved its data directory (`/var/lib/postgresql`),
while almost every guide a learner finds still mounts `/var/lib/postgresql/data`.

Confirmed by the spike: `docker build` with `FROM <pre-pulled tag>` and `docker compose up` use the
local image **without** network access to the registries (BuildKit resolves the tag to the local
digest), so the given Dockerfiles and compose files use plain tags.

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
- **E1 — first boot of `docker` on slow links.** cloud-init installs Docker and pulls ~0.7 GB.
  `MultipassProvider.LAUNCH` and `DefaultLabEngine.CLOUD_INIT_TIMEOUT` are 20 minutes each, and
  the Start log shows nothing but Multipass's wait while it runs. If the spike's throttled-link
  run (20 Mbit/s) needs more than ~12 minutes, raise both to 30 minutes and log a line before the
  wait ("Installing Docker and downloading images, about N minutes on a slow connection"). Small
  PR with tests (senior-developer).
  *Decided in step 2: not needed.* First boot on a 20 Mbit/s link takes about 7–8 minutes
  (Spike results (step 2), (c)); timeouts stay at 20 minutes. The log line before the wait is
  still a small follow-up for the engine (step 2's status), without the timeout change.

### CI (D33)
The Module 3 job appears in `labs-e2e` as soon as `labs/03-docker` has labs. Estimate: VM
creation ~2 min (measured in step 2: 69–104 s on QEMU/KVM, Docker + images from Docker Hub), 8 labs
at 3–6 min each (a cold Maven build of the shop took 34 s in CI, 84–98 s on HCS) → 30–50 min,
inside the 120-minute limit. Pulls: 8 per job (one VM creation; Reset restores `clean`, no
re-pull); each fresh multi-arch pull counts 2 against Docker Hub's limit (index + platform
manifest). GitHub's docs say Docker Hub doesn't rate-limit public pulls from GitHub-hosted
runners; even without that, 16 counted requests are far below the anonymous limit (the spike saw
`ratelimit-limit: 100;w=3600`, 100 per hour per address), and the ECR Public fallback covers a
429. No Docker Hub login in CI or VMs. Maven Central and PyPI are used by 3.3/3.5/3.6 builds. No
workflow change needed: the one-off runs in step 2 used `workflow_dispatch` with `module=3`.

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
- change: `vm-lib/apt.sh` — `devlab_apt_keep_debs` split out of `devlab_apt_cache` (step 2)
- change (only if E1 is needed; step 2: not needed): `devlab-core/.../vm/MultipassProvider.java`,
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
   *Status (2026-12-10):* done, see "Spike results (step 2)". `vms/docker.yaml`,
   `vms/docker-cloud-init.yaml`, `vm-lib/docker.sh` (and `devlab_apt_keep_debs` in `apt.sh`)
   written; the VM launches with `cloud-init status: done` on HCS and in a one-off labs-e2e run
   (QEMU/KVM); lint green; shellcheck clean (0.9.0, inside a VM). No stop condition hit: offline
   builds pull nothing, the stack leaves > 1 GB free in the 2 GB VM, and the 3.8 reinstall keeps
   the images (with `apt-get purge` instead of `remove`). E1 not needed: the timeout raise is
   dropped, but the log line before the silent first boot ("Installing Docker and downloading
   images, a few minutes on a slow connection") is still worth adding: a small engine follow-up
   for senior-developer, not part of this step (no Java change here).
   Review fixes (same branch): checks never pull (`--pull=never`); `devlab_docker_reset` removes
   names tolerantly (by-digest names with `ctr`, which removes only that name), pulls the pinned
   set again and verifies the exact image list; `devlab_image_files` reads the whole list before
   printing (no false PASS for "has no `javac`"), plus `devlab_image_contains`/`_lacks`;
   `devlab_check_volume`; cleanup also at the start of a check; build cache left on purpose (see
   "Checks for Docker work"); `devlab_docker_pull_all` tries every image before failing.
   Retested on a fresh `docker` VM (HCS), see (f2) in the spike results.
3. **Apps `apps-v0.3.0`** (senior-developer + release-engineer): `apps/django-blog` + tests in
   `build.yml`; the two tarballs in `apps-release.yml`; pins in `vm-lib/apps.sh`;
   `devlab_fetch_shop_jar`. *Done when:* release published with `SHA256SUMS`; Django tests green;
   on a real `docker` VM the helpers fetch both tarballs (SHA-256 verified, kept on a second call),
   3.3's solution Dockerfile builds `blog:1.0` and `/health` answers, and a multi-stage build of
   `shop-src` answers health.
   Split like M6's step 5, because the pins need a published release:
   - **3a** `apps/django-blog` + tests, `build.yml` (Python 3.13, `pip install --require-hashes`,
     `makemigrations --check`, `manage.py test`), the two tarballs in `apps-release.yml`. Then tag
     `apps-v0.3.0` on `main`.
   - **3b** `vm-lib/apps.sh` pins (`apps-v0.3.0`: django-blog, shop-src), `devlab_fetch_shop_jar`,
     the real-VM check above.
   *Status 3a (2026-12-12):* django-blog written: Django 5.2.20, asgiref 3.13.0, sqlparse 0.6.1,
   gunicorn 27.0.1 (no further dependencies), plus `tzdata` only on Windows so the tests run on a
   dev machine; every line hash-pinned (wheel + sdist). 11 tests (views, seed posts, 404 without
   debug page, `/health` 200/503, settings from env in a fresh interpreter: missing `SECRET_KEY`,
   `DEBUG`, `DATA_DIR`, `ALLOWED_HOSTS`). `DATA_DIR` is created by the settings (SQLite can't create
   the folder), so a fresh volume works without an extra step. Tarballs: flat paths (`manage.py`,
   `blogsite/`, `blog/`, … / `pom.xml`, `src/main/…`), byte-identical when built twice;
   `shop-src.tar.gz` has no test sources.
   Smoke test before the tag (throwaway 2 GB VM on HCS with Ubuntu's `docker.io` 29.1.3, deleted
   afterwards): the local tarball + a 3.3-style Dockerfile (`python:3.13-slim`, `pip install
   --require-hashes`, user `blog`, `DATA_DIR=/data`, entrypoint `migrate` then `exec gunicorn`,
   `.dockerignore` for `.env`/`db.sqlite3`) built in 24 s; `/health` UP with 3 posts, list and
   detail answer, a made-up URL is a 404 without the debug page, PID 1 is gunicorn, no
   `SECRET_KEY` in `Config.Env`, no `.env`/`db.sqlite3` in the export listing, a post made with
   `manage.py shell -c` is there in a new container on the same volume, an empty `SECRET_KEY`
   stops with the clear message, `docker stop` takes 0.5 s (gunicorn exits 0 on SIGTERM).
   *Released (2026-12-12):* #45 merged (800534b), annotated tag `apps-v0.3.0`; the release run's
   first attempt failed fetching Maven itself from Maven Central (runner network), the re-run
   published all six files + `SHA256SUMS`. Rebuilding both tarballs on Windows from the tag's LF
   bytes gave the same SHA-256 as the release. `shop.jar` in `apps-v0.3.0` has the **same** SHA-256
   as `apps-v0.1.0` (the shop build is reproducible after all); Module 3 keeps the `apps-v0.1.0` pin.
   *Status 3b (2026-12-12):* `vm-lib/apps.sh`: `devlab_apps_fetch` takes an optional release
   (default `apps-v0.2.0`, so Module 2 is unchanged), `DEVLAB_APPS3_VERSION=apps-v0.3.0` with the
   two pins, `devlab_fetch_django_blog <dir>` / `devlab_fetch_shop_src <dir>` (tarball cached in
   `/var/cache/devlab`, extracted root-owned; the lab chowns). `vm-lib/shop.sh`:
   `devlab_fetch_shop_jar <dest>` (no Java, no user), now also used by `devlab_install_shop`.
   Real-VM check on a fresh `docker` VM (HCS, `LabCycleVmTest` with a temporary `3.0-spike` lab,
   removed before the commit; VM deleted afterwards): both tarballs and the jar verified and kept on
   a second call (no output), `shop-src` has no `src/test`, no Java and no `shop` user after
   `devlab_fetch_shop_jar`, a wrong SHA-256 is refused with nothing left behind; as `learner` a
   3.3-style Dockerfile built `blog:1.0` in 12 s and `/health` was UP with 3 posts; a 3.5-style
   multi-stage build of `shop-src` took 167 s (Maven 164 s on this link, spike: 84–88 s), content
   size 168 MB as in the spike, health UP, 5 products, runs as `shop`. The cycle's own solve hit
   the test's 10-minute solve limit because GitHub served `shop.jar` slowly from this network
   (several minutes); the shop build was then finished by hand on the same VM. For the labs:
   setups that fetch `shop.jar` or build shop keep `timeoutSeconds: 600`, and 3.5's solve retries
   the build once (spike (g)).
4. **Labs 3.1, 3.2** + `course.yaml` module 3 (lab-author).
   *Status (2026-12-12):* written. Local real-VM runs were not possible: this network served the
   Ubuntu archive and GitHub at a few KB/s, so the first `docker` VM never finished cloud-init.
   Verification therefore ran in CI: the PR's Module 3 job, plus one-off labs-e2e runs from a
   throwaway branch (`tmp/m7-step4-verify`, never merged) whose temporary labs ran the cases below
   on the CI VM and printed the results. Final run: the cycle passes for both labs; check twice
   gives the same result and leaves no check containers, volumes, images or temp folders; setup
   on a solved VM gives the fresh result; all 37 + 29 tutorial `run` blocks exit 0 as `learner`.
   Wrong solutions fail only their own lines: 3.1 bind mount (volume line, page-in-volume line,
   INFO), no memory limit, port on 127.0.0.1 (port line, curl from the VM address, INFO), legacy
   container left, wrong token, `--restart always` (passes with INFO); 3.2 JDK base (+INFO),
   shell-form ENTRYPOINT and shell-form CMD (exec-form line, PID 1, stop killed after ~10.1 s with
   137 + INFO), no USER, no container (container and products lines). 3.2 timings on CI: setup 2 s
   (cached jar), solve 9 s, check 9 s. Fixed on the way: `tr </dev/urandom | head` under pipefail
   failed setup with SIGPIPE (exit 141); a `docker run --rm` in 3.1's check was still being removed
   when the next setup ran (now a named container removed in the check, and
   `devlab_docker_reset` waits for removals); the base image's own ENTRYPOINT hid a shell-form CMD
   from the exec-form line (Entrypoint and Cmd are now read separately); `DEVLAB_CHECK_LABEL`
   was not exported to `check`'s `bash -c`. PID 1 alone can't show the shell form: Ubuntu's dash
   execs a lone `sh -c` command, so 3.2 reads the image config for it.
5. **Labs 3.3, 3.4** (lab-author).
   *Status (2026-12-12):* written; verified in CI like step 4 (throwaway branch
   `tmp/m7-step5-verify`, never merged). Both cycles pass; check twice is the same with no
   leftovers; setup on a solved VM gives the fresh result; tutorial blocks: 3.3 36 (one non-zero
   on purpose: the `Permission denied` demo on a root-owned volume), 3.4 19, all others 0. Wrong
   solutions, 3.3: `ENV SECRET_KEY`, no `.dockerignore` (`.env` + `db.sqlite3` lines), runserver,
   no `migrate` (health, persistence and the learner's page fail: nothing works without tables),
   `DATA_DIR` off the volume, `DEBUG=1`, no `exec` (PID 1 line): each fails only its own lines.
   3.4: 5432 published (+INFO), password in `compose.yaml`, plain `depends_on`, anonymous db
   volume, no `REDIS_HOST`: one line each. Three fail more lines because the stack really breaks:
   no healthchecks (the check runs while the shop, started before PostgreSQL was ready, is still
   coming up: products, PostgreSQL and Redis lines too), `DB_URL` with `localhost` (shop never
   healthy, proxy never started), containers started with `docker run` (no Compose labels, so
   nothing is found; INFO names it). CI timings: 3.3 setup 2 s, solve 10 s, check 12 s; 3.4 solve
   23 s (`up --wait`), check 1–2 s; the 3.4 stack used 802 MB with 1.16 GB available (shop 352 MiB,
   postgres 78, redis 33, nginx 10), as in the spike. Fixed on the way: 3.4's setup had step 4's
   SIGPIPE pattern.
6. **Labs 3.5, 3.6** (lab-author).
   *Status (2026-12-12):* written; verified in CI like steps 4–5 (throwaway branch
   `tmp/m7-step6-verify`). Both cycles pass; check twice is the same with no leftovers; setup on a
   solved VM gives the fresh result; tutorial blocks 24 + 24, all exit 0 (practice images are
   built offline from `alpine`). Wrong solutions, 3.5: released jar in a JRE image (build-ID line
   + INFO), `shop:fat` tagged as slim (size, build-tools + INFO naming javac/Maven/.m2/source, and
   user, since the fat image runs as root), Maven image as the runtime stage (size at 311 MB, and
   build tools), wrong `sizes.txt`. 3.6: only `.dockerignore` (cache line), only reordered (context
   195 MB + image-files lines), `COPY . .` first with a pip cache mount (cache line). Measured on
   CI: fat 432 MB, slim 168 MB (as in the spike); 3.5 solve 56 s (two Maven builds), check 13 s;
   3.6 setup 2 s (187 MB of junk), solve 5 s, check 7 s, correct context ~40 kB.
7. **Labs 3.7, 3.8** (lab-author).
   *Status (2026-12-12):* written; verified in CI like steps 4–6 (throwaway branch
   `tmp/m7-step7-verify`; the 3.8 cases are spread over four temporary labs to stay under the
   test's 10-minute solve limit). Both cycles pass; check twice is the same with no leftovers;
   setup on a solved VM gives the fresh result (for 3.8: Docker purged again, 6 s). Tutorials: 3.7
   23 blocks, 3.8 7 blocks (no Docker commands: its terminal opens after setup removed Docker), all
   exit 0. 3.7 wrong solutions: port on every address (+INFO), no volume, `shop:1.0` rebuilt after
   the push (digest line), the diff ID as `jar-layer` (layer line + INFO): one line each. The
   manifest had 8 layers. 3.8: a correct one-line `.list` passes like the deb822 solve;
   `trusted=yes` and `Trusted: yes` fail only the trust line; Ubuntu's `docker.io` fails the
   three install lines (+INFO; the stack itself runs). Stack faults, one at a time: Redis
   published (ports line + INFO), password left in `compose.yaml`, `.env` 644, `docker` disabled:
   one line each; volume at the wrong path: volume + persistence lines; nginx port: products +
   persistence; `DB_URL` with `localhost`: shop never healthy, so running, healthy, products and
   persistence fail. CI timings: 3.8 setup 6 s, solve 33 s (apt fetched 10.8 MB of 94 MB, the rest
   from the cached debs; images all from disk), check 19 s including the `down`/`up`; 3.7 solve 5 s,
   check 3 s.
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
   *Status (2026-12-12):* release prep in PR #51 (notes, README, version 0.3.0); all four packages
   built and smoke-tested by its `release.yml` runs (nothing published). Windows by hand (the
   run's `devlab-0.3.0-windows-x64.zip`, own data folder, Windows 11, HCS, Multipass 1.17):
   `--version` 0.3.0, doctor all OK, `list` shows Module 3. First pass: 3.4 and 3.8 cycles
   correct, but each Reset spent 83 to 442 s downloading `shop.jar` from GitHub inside the VM; fixed
   in #52 (the jar is in `clean`, D28). Second pass on the rebuilt package, fresh VM: **3.4** start
   459 s (VM creation) → 0/11 → solved (22 s) → 11/11 (check 6 s) → reset 35 s → 0/11; **3.8**
   start 46 s → 1/14 (the trust line passes with no Docker source) → solved (60 s) → 14/14 (check
   25 s) → reset 46 s → 1/14. UI: 401 without the login code, a code works once (303 + cookie, then
   401), course, 3.4, 3.8 and Settings pages 200; listens on 127.0.0.1 only. Release security
   review: OK to release (its two low findings fixed in #50). labs-e2e on main green for all three
   modules (manual run 2026-12-12, after step 7).
   *Released (2026-12-12):* tag `v0.3.0` → `release.yml` built, smoke-tested and published all eight
   packages (Windows `.msi`/`.zip`, macOS arm64/x64 `.dmg`/`.zip`, Linux `.deb`/`.tar.gz`) and
   `SHA256SUMS`; the downloaded files all match it, and the release text is `docs/releases/v0.3.0.md`.
   *Follow-ups after v0.3:* Module 2's VMs also download `shop.jar` at every Start/Reset (same fix
   as #52); `cloud-init status --wait` gives up after 20 minutes (`DefaultLabEngine`), close on a
   slow link for the docker VM; Maven Central answers CI runners with 429 now and then (3.5's solve
   retries three times; a re-run of the job passes); 3.8's setup prints apt/dpkg progress into the
   Start log.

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
  - 3.7: registry on `0.0.0.0:5000`; no volume; `shop:1.0` rebuilt after the push (index
    digest line); the diff ID from `docker inspect` as `jar-layer` (layer line + INFO).
  - 3.8: Ubuntu's `docker.io`; repo with `trusted=yes` (one-line) and with `Trusted: yes`
    (deb822); a correct deb822 `docker.sources` passes; one fault left (each of the four, one at
    a time); Redis still on `0.0.0.0:6379`; password still in `compose.yaml`; `.env` mode 644;
    `docker` disabled at boot.
- 3.8 lock-out safety: Docker's iptables rules never touch port 22; a learner's `ufw` change
  locking devlab out still gives M6's E1 message.

## Decisions (approved 2026-12-10)

| # | Topic | Options and trade-offs | Recommendation |
|---|---|---|---|
| D26 | Module 3 VMs and size | (a) **one `docker` VM, fixed 2 CPU / 2 GB / 20 GB** on both profiles: the Compose stack and a Maven build fit; 2 GB on lite is still less than Module 2's 3 GB worst case. (b) `size: standard` (1 GB on lite): no special case, but shop + PostgreSQL + Redis + nginx + dockerd don't fit in 896 MB and Maven would OOM. (c) two VMs (`docker` + a second for 3.7/3.8): pushing to a registry on another host teaches `insecure-registries`/TLS and a "real" fresh server, but +2 GB and multi-VM checks. | **(a)**. Revisit (c) only if a later module needs a second Docker host. |
| D27 | Installing Docker Engine | (a) **Docker's apt repo (fingerprint-checked key, deb822 `Signed-By`), exact pinned versions, installed by cloud-init** so it is in `clean`; debs kept in the apt cache; `learner` in the `docker` group (root-equivalent, but `learner` already has passwordless sudo). Labs 3.1–3.7 start ready; 3.8 removes it and the learner installs it. (b) learner installs in 3.1 and every later setup installs from the cached debs (D21 style): "install" taught early, but +30–60 s per Start/Reset and no pre-pulled images without a daemon in `clean`. (c) Ubuntu's `docker.io`: in the archive, but not what Docker's docs teach, older and lags on Compose/Buildx. | **(a)**. Bump `DEVLAB_DOCKER_VERSION` by PR, not automatically. |
| D28 | Base images and rate limits | (a) **pin each image by index digest in `vm-lib/docker.sh`, pre-pull in cloud-init (part of `clean`), Docker Hub first, ECR Public (`public.ecr.aws/docker/library`) as fallback for the same digest**; no credentials. ~8 pulls once per VM. (b) pull at lab setup: always current, but Docker Hub's anonymous limit (100 pulls per hour per IP, a multi-arch pull counts 2, shared by a school's NAT) and ~0.7 GB at every Start/Reset. (c) mirror the images to our GHCR: fast, no limits, but devlab would redistribute third-party binaries (§4 forbids it) and carry their licences. | **(a)**. If the spike shows builds pull despite local images, the given files pin `@sha256:`. |
| D29 | `apps/django-blog` | (a) **Django 5.2 LTS, one model, SQLite in `DATA_DIR`**, gunicorn, env-only settings, `/health`, hash-pinned requirements; source tarball in `apps-v0.3.0` with SHA-256. Smallest; the SQLite file teaches volumes. (b) PostgreSQL via `DATABASE_URL`: needs psycopg and a DB container already in 3.3, overlapping 3.4. (c) both, like shop's D11: more code and tests for no Module 3 lesson. | **(a)**; add (c) later only if Module 4/7 need it. PyPI is used inside container builds in Module 3 (extends D22). |
| D30 | Shop source and builds in the VM | (a) **3.2/3.4/3.7/3.8 package the released `shop.jar` (apps-v0.1.0); 3.5 builds `shop-src.tar.gz` with Maven in a build stage (Maven Central at build time); 3.6 uses django-blog (pip)**. Only one lab pays a Maven build; each app gets a "real" build lesson. (b) everything from source with Maven: realistic, but 2–5 min and Maven Central downloads at every Start/Reset/Check of four labs, and CI time doubles. (c) 3.5 on go-hello (golang → scratch): dramatic, offline once pulled, but +~850 MB golang image and the shop is never built from source. | **(a)**. |
| D31 | How checks prove Docker work | (a) **read Docker's own state (`inspect`, compose JSON, registry API), test the image with the check's own throwaway container, base image by layer prefix, file lists by `docker export`, a setup token for "built from this source", the check rebuilds for cache tests, one size method fixed by the spike**; file text only for "secret not written here". (b) parse Dockerfiles/compose files: simple, but many valid styles and easy to satisfy without working. (c) only probe the learner's running containers: accepts containers started by hand that don't match the files. | **(a)**. |
| D32 | 3.8 "fresh server" | (a) **setup removes the Docker packages, repo, key and group (`apt-get purge`; image data and cached debs stay; a plain `remove` breaks the reinstall, spike (j))**; the learner installs Docker and fixes a broken stack; the README says the base images are already on disk. No extra VM, no Hub pulls. (b) a second VM without Docker: truly fresh, but every attempt pulls ~0.7 GB from Docker Hub (limits, time) and +1 VM. (c) "offline server": images as a `docker save` tarball that the learner `docker load`s: teaches `load`, +~1 GB disk and a step unrelated to the boss. | **(a)**. |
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
- **First VM creation time**: Docker + ~0.7 GB of images on a slow home connection could approach
  the 20-minute launch/cloud-init limits. Measured in step 2: about 7–8 minutes at 20 Mbit/s, so
  E1 is not needed; a much slower link still could, and the Start log is silent meanwhile (a log
  line is a small engine follow-up, see step 2's status).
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
- `apps-release.yml` rebuilds every artifact on each `apps-v*` tag. Expected: a new `shop.jar`
  with a different SHA-256; in fact `apps-v0.3.0`'s jar has the same SHA-256 as `apps-v0.1.0`'s
  (step 3). Module 3 keeps using the `apps-v0.1.0` jar, so there is a single shop.jar pin.

## Spike results (step 2)

Run 2026-12-10 on the main Windows dev machine (Windows 11 Pro, 32 GB RAM), Multipass 1.17.0+win,
HCS driver, and in one-off labs-e2e runs (GitHub `ubuntu-24.04` runner, Multipass 1.17.2,
QEMU/KVM, `workflow_dispatch` with `module=3`, `lab=3.0-spike`, from a throwaway branch deleted
afterwards). A temporary lab `labs/03-docker/3.0-spike` (setup prints `SPIKE …` lines; solve runs
the heavy measurements; removed before the commit) was run by the real-VM test:
`./mvnw -B -o -Pvm-tests -pl devlab-core -am test -Dtest=LabCycleVmTest -Ddevlab.it.lab=3.0-spike`
with its own `devlab.it.home`. Every cycle did start → check → solve → check → **Reset → setup
again**, so the setup probes ran on a new VM and again after `clean` was restored. Extra
measurements ran by hand inside throwaway VMs (`multipass exec`): a plain 2 GB VM to read versions
and digests and to test the helpers, a fresh VM with a throttled link, and a 1 GB VM. All spike
VMs were deleted afterwards (`multipass delete --purge` of those names only).

Runs: HCS cycle green in 410 s (first helper version) and, with the final `vm-lib/docker.sh`, a
new VM whose Start (cloud-init, `clean`, setup) passed; its solve was cut off by a host network
flap (below), and the re-run of the full cycle on that VM was green in 450 s. labs-e2e (QEMU/KVM):
run 48550418180 failed in cloud-init (the untag bug in (b)), 48553868844 had cloud-init made
non-fatal on the throwaway branch to print the log, then 48557295404, 48560111209 (final helper)
and 48562374717 (final helper, Maven output printed) were green.

Host note (HCS): during one run the Multipass switch dropped carrier twice for every VM (guests got
DHCP back within 4 s), but Multipass then reported "IP not available" and `stop`/`restart` failed
until the VM was powered off (`multipass stop --force`) and started. Not caused by Docker (an idle
VM without Docker activity was hit the same way); M6 saw similar `multipass info` time-outs.

Guest: Ubuntu 24.04.5 LTS, kernel 6.8.0-147-generic on both drivers; the 2 GB VM sees 1902 MB
(HCS) / 1960 MB (QEMU) in `free -m`, ~340 MB used after boot with Docker running.

**(a) Docker Engine (D27).** Pinned the newest stable on Docker's `noble` repo:
`docker-ce`, `docker-ce-cli`, `docker-ce-rootless-extras` 5:29.10.1-1~ubuntu.24.04~noble,
`containerd.io` 2.4.2-4~ubuntu.24.04~noble, `docker-buildx-plugin` 0.39.1-1~ubuntu.24.04~noble,
`docker-compose-plugin` 5.8.1-1~ubuntu.24.04~noble (`docker-ce-rootless-extras` is a Recommends of
`docker-ce`, so it is pinned too; without it apt would pick the newest). Docker's key at
`https://download.docker.com/linux/ubuntu/gpg` has primary fingerprint
`9DC8 5822 9FC7 DD38 854A E2D8 8D81 803C 0EBF CD88` (as in Docker's install docs) and one signing
subkey; `devlab_docker_repo` compares the primary fingerprint only and refused a wrong expected
value (rc 1, no source written). Install: 94 MB of debs; 16 debs / 92 MB stay in apt's cache
(Docker's 6 plus the base packages), the same after Reset. `docker info`: storage driver
`overlayfs` with `driver-type io.containerd.snapshotter.v1`, i.e. the **containerd image store**
(Docker 29's default), cgroup v2. Images live in `/var/lib/containerd` (2.1 GB); `/var/lib/docker`
stays under 1 MB. `learner` is in `docker`; `docker` and `containerd` enabled.

**(b) Images (D28).** Tags, versions and sizes: see the Images table. All 8 index digests are the
same on Docker Hub and ECR Public: the HCS VMs pulled all 8 from ECR Public by digest (Docker Hub
answered 429 at the time) and the QEMU VMs all 8 from Docker Hub by the same digests; HEAD requests
on both registries returned the same `Docker-Content-Digest`. One digest per image, no second pin.
Under the containerd store an image's ID **is** its index digest, so `devlab_docker_pull` checks
the result with `docker image inspect -f '{{.Id}}'`. Images present after Reset: yes, all 8 by ID,
on both drivers (part of `clean`).
- Docker Hub's anonymous limit was reported as `ratelimit-limit: 100;w=3600` (100 per hour per
  address, not per 6 hours). A fresh multi-arch `docker pull` counts 2 (index + platform
  manifest), an up-to-date re-pull 0. `docker buildx imagetools inspect --format '{{json
  .Manifest}}'` on 12 tags used up the whole hour (it GETs every platform manifest): read digests
  with HEAD requests to the registry API instead.
- From this machine's network Docker Hub's blob downloads crawled at 35–55 KB/s for about an hour
  (with and without traffic shaping), while ECR Public and `download.docker.com` ran at full speed
  (4 MB/s). A plain `docker pull` never gives up, so `devlab_docker_fetch` stops a pull that
  receives less than 5 MiB in 60 s while containerd still has downloads open, and the rest of that
  run asks ECR Public first: a crawling Docker Hub costs one 60-second window (all 8 images in
  194 s instead of hanging). Stopping the `docker pull` client cancels the pull in the daemon.
- Found in CI: `docker image rm docker.io/library/<name>@<digest>` also untags `<name>:<tag>` on that
  digest under the containerd store, so the first QEMU run had no images and cloud-init failed
  (`status: error`, Start: "did not finish its first-boot setup"); on HCS all pulls came from ECR (a
  different name) and hid it. The extra by-digest name is now removed with
  `ctr -n moby images rm` (containerd's client, Docker's namespace), which removes only that name;
  `docker image ls` then shows each image once.

**(c) First boot and download (decides E1).**
- HCS: `cloud-final` finished 196 s after kernel start (Docker ready at 62 s, the 8 images in
  134 s, all from ECR Public); devlab's Start reached setup after ~4 min (launch, cloud-init,
  stop, `clean` snapshot, start). `cloud-init analyze` is useless on HCS: the guest clock jumps
  from local time to UTC during the first boot (negative stage times); the journal's monotonic
  timestamps are reliable.
- QEMU (CI): `Creating VM` → launched with `status: done` in 69–104 s, including the Ubuntu image
  download; cloud-init itself ~85 s (debs at 139 MB/s, images from Docker Hub).
- HCS with the final helper: Docker Hub crawled on the first image, the watchdog switched to ECR
  Public after 60 s, all 8 pinned, `status: done`.
- Download per VM creation: 583 MB of image blobs (containerd's content store) + 94 MB of Docker
  debs + apt lists ≈ 0.7 GB (eth0 received 697–706 MiB).
- 20 Mbit/s: a fresh plain VM with ingress shaped by `tc` (IFB + `tbf rate 20mbit`, measured
  17 Mbit/s), running the same steps as cloud-init (`apt-get update`, base packages,
  `devlab_docker_install`, `devlab_docker_pull_all`): update 3 s, base packages 6 s, Docker 52 s,
  images ~305 s at link speed, 706 MiB. Two Docker Hub downloads crawled (above) and were ended by
  hand after ~250 s and ~200 s; with the watchdog that costs 60 s once. So **first boot ≈ 7–8 min
  at 20 Mbit/s** (cloud-init ~6–7 min + boot/snapshot ~1 min), well under the ~12 min that would
  trigger E1. **E1 is not needed**; no Java change.

**(d) Disk.** `df -h /` in the VM: 4.4 GB used after creation (same after Reset), 5.8 GB after a
3.5-style session (fat + slim + pip images, 1.5 GB build cache). `docker system df`: images
2.19 GB, nothing else. Host (HCS): after creation `1.avhdx` (`clean`) 5.63 GB + current disk
0.68 GB = 6.3 GB; after the builds the current disk grew to 2.61 GB = 8.2 GB. QEMU host file sizes
were not measured (labs-e2e keeps no host disk data); the in-VM numbers are the same as on HCS
(4.4 GB → 5.3 GB used).

**(e) Offline (D28 holds).** With outbound TCP 80/443 rejected (iptables and ip6tables; Docker Hub
checked unreachable), on both drivers and both passes: `docker run --rm alpine:3.25` 0.4 s;
`docker build` `FROM eclipse-temurin:21-jre-noble` 0.8–1.0 s; a multi-stage build
`FROM maven…` → `FROM python:3.13-slim` 1.3–1.6 s; `docker compose up -d --wait` with nginx,
redis, postgres (healthcheck) and a `build:` service 4.3–7.8 s, db healthy. `docker events` during
that time: only `create`/`tag`, no `pull`. BuildKit's "load metadata" step resolves the tag to the
local digest (`resolve …@sha256:d8c4… 0.0s done`). So the given Dockerfiles and compose files use
plain tags; no `@sha256:` needed.

**(f) Helper tests (`vm-lib/docker.sh`).** Wrong key fingerprint → refused, no source written.
Wrong digest → rc 1 after 3 rounds on both registries, no tag left. Docker Hub blocked
(iptables REJECT of its addresses) → the same digest from ECR Public in 3–4 s. `devlab_docker_reset`
after a learner-like mess (2 containers, 3 volumes, a network, `myweb:1` tagged from nginx, a
learner build tagged `nginx:1.30-alpine`, `registry:3` deleted) → exactly the pinned list, no
containers/volumes/networks/build cache, in 3.7–10 s: nginx re-tagged from local content (no
download), `registry:3` pulled again (13 MiB). Check helpers: `devlab_image_has_base` (slim on
the JRE image: yes; fat on the Maven image: yes), `devlab_image_files` (build-tool paths: slim 0,
fat 2846), `devlab_check_container` + `devlab_container_ip` + `devlab_wait_http` (slim healthy at
its bridge address, runs as `shop`), `devlab_check_cleanup` (no labelled containers left).

**(f2) Retest after the step-2 reviews** (fresh `docker` VM on HCS, LabCycleVmTest with a
temporary lab: start → check FAILS → solve → PASSES → Reset → FAILS; 35 assertions in the VM, all
ok). `devlab_docker_reset` on a mess with a by-digest pull of the pinned nginx (`nginx@<digest>`),
a tag on that pull (`mynginx:v1`), `nginx:latest` on the pinned nginx digest, a non-pinned
by-digest pull from ECR plus a tag on it, a learner build moved onto `redis:8-alpine`, a dangling
build, `registry:3` deleted, containers (one with an anonymous volume), a named volume and a user
network → rc 0, exactly the 8 pinned tags on their digests, no `@sha256:` names left in
containerd; a second reset → rc 0. Two things seen and handled: moving a pinned tag leaves the
pinned image as `moby-dangling@<digest>` (kept, so it is re-tagged without a download), and
`devlab_docker_pull_all` now tries every image before failing. With port 443 blocked and
`alpine:3.25` deleted: rc 1 after 73 s, but `redis:8-alpine` was already back on its digest from
local content; unblocked → rc 0 in 5 s. Under `pipefail`: `! devlab_image_files <maven image> |
grep -q 'bin/javac$'` is now correctly false (the old helper gave a false PASS);
`devlab_image_lacks`/`_contains` give the right answer for the JDK and JRE images and are false for
a missing image. `devlab_check_container` and `devlab_image_files` on a missing image fail without
pulling (`--pull=never`). `devlab_container_ip` fails for a missing network or container;
`devlab_wait_http` gives up at its deadline (3 s); `devlab_check_volume` volumes and check images
are removed by cleanup, the pinned image a check tagged stays; `devlab_check_trap` cleans leftovers
at the start and keeps the script's exit code. Shellcheck 0.9.0 clean inside the VM.

**(g) Builds.**
- Maven multi-stage build of the shop source (`pom.xml` + `src/main`, `mvn -B -q -DskipTests
  package` in `maven:3.9-eclipse-temurin-21-noble`, jar copied into the JRE image): cold on HCS
  84–88 s, in CI 27–30 s; 129–135 MiB from Maven Central (test-scoped dependencies included);
  peak `used` 680–750 MB of the 2 GB VM (≥ 1.15 GB still available). The one-stage fat build
  (`COPY . .`, Maven in the final image) took 98–117 s on HCS, 34–35 s in CI. The POM sets
  `finalName` `shop`: the jar is `target/shop.jar`. In one CI run both Maven builds failed
  after ~32 s without downloading anything (the quiet `-q` log kept no reason); the runs before and
  after downloaded normally. Treat it as the "Maven Central availability" risk: 3.5's solve and
  check should retry the build once.
- Sizes (D31):

  | Image | `.Size` = `docker image ls` DISK USAGE | CONTENT SIZE | `docker save \| wc -c` | Layers |
  |---|---|---|---|---|
  | fat | 1218 MB | 432 MB | 431.8 MB | 12 |
  | slim | 551 MB | 168 MB | 168.2 MB | 7 |
  | slim / fat | 45 % | 39 % | 39 % | |

  Under the containerd store `.Size` (the only size `--format` offers) counts the unpacked
  snapshot **and** the compressed blobs; the default `docker image ls` table shows both columns
  ("DISK USAGE", "CONTENT SIZE"). **Size method for 3.5: CONTENT SIZE** (what a push or pull moves),
  which the README teaches from the table and the check measures with `docker save | wc -c` (equal
  within 0.1 %). Thresholds: slim ≤ 50 % of fat (39 % measured) and ≤ 250 MB (168 MB measured);
  by `.Size` the plan's 400 MB cap would fail a correct answer (551 MB) and 45 % is too close to 50 %.
- `pip install --no-cache-dir "Django>=5.2,<5.3" gunicorn` in `python:3.13-slim`: 20 s on HCS,
  8.5 s in CI, 8 MiB from PyPI (Django 5.2.20, gunicorn 27.0.1, asgiref 3.13.0, sqlparse 0.6.1).

**(h) Memory (D26 holds).** The 3.4 stack under Compose (shop from the released jar on the JRE
image, `postgres:17-alpine`, `redis:8-alpine`, `nginx:1.30-alpine`, healthchecks, `--wait`):
- 2 GB VM: up in 18–28 s; `docker stats` shop 346–361 MiB, postgres 43–80 MiB, redis 7–33 MiB,
  nginx 3–10 MiB; dockerd + containerd 163–184 MB RSS; `used` 783–815 MB, available ≥ 1.07 GB
  throughout, PSI memory ~0, no OOM kill, no swap (Multipass VMs have none). No memory pressure.
- 1 GB VM (same stack): it runs (no OOM, no restarts), but available memory fell to 137 MB, the
  page cache was squeezed to 250 MB, and PSI `some` total reached 486 ms (2.6 ms on 2 GB). No room
  for a Maven build next to it. Confirms D26: 2 GB fixed size.
- `eclipse-temurin:21-jre-noble` has `/usr/bin/curl`, so shop's Compose healthcheck can use curl.
- Redis: only `GET /api/products/{id}` is cached (`products::<id>`, TTL 60 s); the product list is
  not. 3.4's Redis line must request single products (row updated).

**(i) Attestations and push (3.7).** A default `docker build` (Docker 29.10.1, Buildx 0.39.1,
containerd store) creates an OCI image index: the `linux/amd64` manifest plus an attestation
manifest (`unknown/unknown`, `vnd.docker.reference.type: attestation-manifest`). The local image
ID is the index digest. Pushing to `registry:3` stores that index
(`application/vnd.oci.image.index.v1+json`, 2 entries) and the registry's `Docker-Content-Digest`
for the tag equals the local image ID. 3.7's check compares those two and follows the index to
the VM's platform for layers (row updated; the plan said "config digest").

**(j) 3.8's path (D32 holds, with `purge`).** `apt-get remove` of the six packages + source + key +
`groupdel docker` → learner-style reinstall from Docker's docs: the packages install from apt's
cache (0 B downloaded) but `docker.socket` fails ("Failed to resolve group docker") and `docker`
stays inactive. Cause: after `remove`, `docker-ce` is in dpkg's `rc` state, so its postinst runs as
an upgrade (`configure <old version>`) and skips `groupadd docker`. With **`apt-get purge`**
instead: reinstall in 6–16 s, 0 B downloaded, `docker` group created, `docker`/`containerd` active
and enabled, all 8 images still there by ID (`/var/lib/containerd` survives a purge), still the
containerd store; same on HCS and QEMU. 3.8's setup must purge (row and D32 updated). If Docker has
released a newer version than the pin by then, the learner's `apt-get install` downloads it
(only the pinned debs are cached); the images stay usable.

**(k) Networks.** Multipass's network was 10.97.0.0/24 on both drivers; Docker's `docker0` is
172.17.0.0/16 and new networks (including Compose's default) get 172.18/16, 172.19/16, … No
overlap. `docker0` shows up in `ip -4 addr`, so checks use `devlab_vm_address` (the default-route
interface) rather than the first global address.

**What the plan got wrong** (now corrected above): download ~0.7 GB, not 0.5 GB; Docker Hub's
anonymous window is 100 per hour, and a multi-arch pull counts 2; 3.5's size method and cap (the
400 MB cap only works for the compressed size); 3.7 compares index digests, not a config digest;
3.4's Redis key appears only for single-product requests; 3.8's setup needs `purge`, not
`remove`; CI VM creation takes ~2 min, not 6–8.
