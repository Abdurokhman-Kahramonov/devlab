# devlab — a free, local DevOps lab

> Working name: `devlab` (placeholder — rename before the first public release).
> This file is the single source of truth for the project. Read it fully before writing code.

---

## 1. What we are building

An **open-source DevOps practice lab** that runs **entirely on the learner's own computer**.

- The learner installs **two things**: Multipass (VM manager) and the devlab app.
- They open devlab → a **web UI** opens in their browser (`http://127.0.0.1:7777`).
- They pick a lesson, click **Start**, get real Ubuntu VMs and a **terminal in the browser**, solve the task, click **Check**, and see ✅/❌ per requirement.
- Everything the lessons teach (nginx, Postgres, Docker, Kubernetes, Jenkins, Prometheus…) is installed **inside throwaway VMs**, never on the learner's machine.

### Goals
1. Zero-friction setup: download, install, click. No Java, no Git Bash, no WSL required.
2. Real skills: learners type real Linux commands in a real terminal. The UI removes busywork, not learning.
3. Instant feedback: every exercise has an automatic checker.
4. Safe to break: every environment can be reset in one click.
5. Easy to contribute: a new exercise = a folder with YAML + Markdown + two bash scripts. No Java needed.

### Non-goals (for now)
- No hosted/cloud version, no accounts, no login, no telemetry.
- No in-browser code editor (learners use `nano`/`vim` in the terminal — that is part of the skill).
- No mobile support.

---

## 2. Curriculum (what learners practice)

8 modules and a Capstone (module id 9). Exercise IDs are `<module>.<number>-<slug>`. Exercises are **original content** — the topic order is inspired by an existing course, but no text, names or branding from any course may be copied.

| # | Module | Environment (VMs) |
|---|---|---|
| 1 | Foundation: Linux, processes, bash, systemd, networking | `lab1`, `lab2` |
| 2 | Rented VMs: Nginx, DNS, deploy, backups, Postgres, scaling, LB | `lb`, `web1`, `web2`, `db` |
| 3 | Docker | `docker` |
| 4 | Kubernetes | `k8s` (a three-node k3d cluster inside) |
| 5 | CI/CD | `ci`, `gitlab` (5.6 only) |
| 6 | AWS & GCP | `cloud` with an emulator inside: simulated locally and free, no cloud account (owner, 2026-12); plan: `docs/plans/m13-module6.md` |
| 7 | Observability | `mon`, `k8s` (7.1 only) |
| 8 | Security | `lb`, `web1`, `db` (8.1, 8.2, 8.8), `sec` with Juice Shop (8.3, 8.4), `ci` (8.5–8.7); plan: `docs/plans/m11-module8.md` |
| 9 | Capstone | `cap` (Gitea, runner and a one-node cluster inside); plan: `docs/plans/m12-capstone.md` |

Full lab list: see **Section 13**.

---

## 3. Architecture

```
┌──────────────────────── Learner's computer (Windows / macOS / Linux) ────────────────────────┐
│                                                                                                │
│   Browser  ──HTTP/HTMX + WebSocket──►  devlab app (Spring Boot, 127.0.0.1:7777)               │
│                                          │            │                                        │
│                                          │            └── ProcessBuilder ──► Multipass CLI     │
│                                          │                                     │               │
│                                          └──────── SSH (Apache MINA SSHD) ───► Lab VMs (Ubuntu)│
│                                                                                                │
│   devlab CLI (picocli, thin) ──HTTP──► devlab app        (optional, power users + CI)          │
└────────────────────────────────────────────────────────────────────────────────────────────────┘
```

### Key design rules
1. **Host stays clean.** Nothing is installed on the host except Multipass and devlab.
2. **Lab content never runs on the host.** `setup.sh` / `check.sh` are copied into a VM over SSH and executed there. The host only parses YAML/Markdown (data, never code).
3. **VMs are disposable.** Every VM is defined by a cloud-init file. Reset = restore snapshot, or delete + recreate.
4. **Names, not IPs.** VM IPs can change after a host reboot. On every `start`, devlab writes `/etc/hosts` into every running lab VM so configs use `web1`, not an IP.
5. **Only the current lab's VMs run.** Starting a lab stops VMs it doesn't need (saves RAM).
6. **One engine, many front doors.** Web UI controllers and the CLI both call the same `LabEngine` service.
7. **Terminal = SSH from Java.** devlab owns an SSH key, injected into VMs via cloud-init. The browser terminal is an SSH session with a PTY on the VM side, piped over WebSocket. (Avoids Windows host PTY problems entirely.)

---

## 4. Tech stack

### devlab app (host)
| Part | Choice | Notes |
|---|---|---|
| Language | Java 25 LTS (fallback: Java 21 if a dependency requires it) | |
| Framework | Spring Boot (latest stable) | Spring MVC, not WebFlux. Currently 4.2.0 |
| Build | Maven, multi-module | Maven Wrapper (`mvnw`) pins the Maven version |
| Templates | Thymeleaf | Server-rendered HTML |
| Interactivity | HTMX 2.x (+ Alpine.js 3.x when a page needs it) | Vendored files, **no npm, no build step**. Alpine isn't loaded today; the CSP forbids eval, so use Alpine's CSP build if it is added. |
| Terminal | xterm.js (`@xterm/xterm`) + fit addon | Vendored |
| WebSocket | `spring-boot-starter-websocket` | Raw WebSocket handler (no STOMP) |
| Live logs | `SseEmitter` (Server-Sent Events) | |
| SSH client | Apache MINA SSHD (`sshd-core`) | Exec + PTY shell + SCP/SFTP |
| YAML | Jackson 3 `tools.jackson.dataformat:jackson-dataformat-yaml` | Jackson 3 everywhere (Spring Boot 4 default), `devlab-core` included |
| Markdown | commonmark-java (+ GFM tables extension) | |
| CLI | picocli | Thin HTTP client to the running app |
| Storage | JSON files in `~/.devlab/` via Jackson | No database |
| Tests | JUnit 5, AssertJ, Mockito, Spring Boot Test | |
| Formatting | Spotless + google-java-format | `spotless:check` runs in `verify`; fix with `mvnw spotless:apply` |
| Packaging | jlink + jpackage | `.msi` / `.dmg` / `.deb` + portable zip |
| Styling | Hand-written CSS (optionally Pico.css as base) | No Tailwind (needs a build step) |

### Inside the VMs
- Ubuntu 24.04 LTS, cloud-init, bash.
- Each module installs what it teaches (nginx, PostgreSQL, Docker Engine, k3d, Jenkins, GitLab CE, Prometheus, Grafana, Loki, Alloy, etc.) — always from official sources, at lab start time. **devlab never redistributes third-party binaries.**

### Demo apps (deployed by learners)
- `apps/shop` — Spring Boot + PostgreSQL + Redis + Actuator + Micrometer Prometheus. Has **chaos endpoints** (see Section 11).
- `apps/go-hello`, `apps/py-hello` (Flask), `apps/django-blog` — tiny apps for the lessons that need them.

### Project infrastructure
- GitHub (public repo), GitHub Actions (build, tests, lab lint, releases), GitHub Releases (installers + demo app artifacts). No images of our own on GHCR (D38).

### 2026 tech notes (already decided — don't use the outdated option)
- **Kubernetes ingress:** the community `ingress-nginx` controller is retired (no patches since March 2026). Use **Traefik** (built into k3d/k3s) and **Gateway API**.
- **Log shipping:** Promtail is end-of-life (March 2026). Use **Grafana Alloy**.
- **AWS emulation:** LocalStack now requires an account + auth token, so it is not used. Module 6 is simulated locally and free, without any account, card or token (owner, 2026-12): **Floci** (MIT) for AWS and **floci-gcp** (MIT) for one Google Cloud lab, pinned, only inside the VM (D81, D82). AWS's own emulator (November 2026) doesn't evaluate rights as AWS does, and says so.
- **Infrastructure as code:** **OpenTofu** (MPL-2.0), not Terraform (BUSL 1.1 since 2023); providers from OpenTofu's own builds, pinned, from a local mirror (D70, D71).
- **Multipass on Windows:** 1.17+ uses the new HCS driver (works on Windows Home too). Hyper-V and VirtualBox drivers are deprecated — don't depend on them. Verify snapshot support on HCS in Milestone 1.

---

## 5. Repository layout

```
devlab/
├── project.md                  # this file
├── CLAUDE.md                   # rules for Claude Code (see Section 16)
├── README.md                   # user-facing: what it is, install, screenshots
├── CONTRIBUTING.md             # how to write a lab
├── LICENSE                     # MIT (code)
├── LICENSE-CONTENT             # CC BY 4.0 (labs/ text)
├── .gitattributes              # force LF for scripts (see below)
├── .editorconfig
├── pom.xml                     # parent POM
├── .claude/agents/             # Claude Code subagents: architect, senior-developer, lab-author, tester, code-reviewer, security-reviewer, release-engineer
├── docs/plans/                 # one plan per milestone/feature, written by the architect
│
├── devlab-core/                # pure Java, no Spring: model, lab loader, engine, VM provider, SSH
│   └── src/main/java/dev/devlab/core/
│       ├── model/              # Lab, LabSummary, VmSpec, CheckReport, CheckItem, Progress...
│       ├── labs/               # LabRepository (loads labs/ from a directory), LabValidator
│       ├── vm/                 # VmProvider interface, MultipassProvider, HostsFileSync
│       ├── ssh/                # SshKeyManager, SshClientService, RemoteExec, ShellSession
│       ├── engine/             # LabEngine, DefaultLabEngine, JobManager, LogSink
│       ├── progress/           # ProgressStore (JSON)
│       └── doctor/             # DoctorService (checks Multipass, RAM, CPU, disk)
│
├── devlab-app/                 # Spring Boot: web UI, REST/HTMX endpoints, WebSocket terminal
│   └── src/main/
│       ├── java/dev/devlab/app/
│       │   ├── DevlabApplication.java
│       │   ├── config/         # CoreConfig (DevlabCore bean), LoopbackOnlyCustomizer, PortPicker, RunningInstance, StartupBrowser
│       │   ├── security/       # SessionToken, TokenFilter, HostHeaderFilter, OriginFilter, SessionFile (session.json)
│       │   ├── web/            # Page/Lab/Job/Vm/Setup/SettingsController, ErrorAdvice, MarkdownRenderer, SettingsLocaleResolver
│       │   └── terminal/       # TerminalWebSocketHandler, TerminalHandshakeInterceptor, WebSocketConfig
│       └── resources/
│           ├── application.yaml
│           ├── templates/      # Thymeleaf: layout, map, lesson, vms, setup, fragments/
│           └── static/
│               ├── css/app.css
│               ├── js/app.js   # terminal wiring, small helpers
│               └── vendor/     # htmx.min.js, xterm.js, xterm.css, addon-fit.js, fonts/ (Geist); pinned, see VERSIONS.md
│
├── devlab-cli/                 # picocli thin client
│   └── src/main/java/dev/devlab/cli/
│
├── labs/                       # ALL lab content (data only)
│   ├── course.yaml             # module list, order, titles (en + uz)
│   ├── 01-foundation/
│   │   ├── module.yaml
│   │   └── 1.1-shell-basics/
│   │       ├── lab.yaml
│   │       ├── README.md       # task, English
│   │       ├── README.uz.md    # task, Uzbek (optional per lab)
│   │       ├── TUTORIAL.md     # Learn step, English (required; 6.7)
│   │       ├── TUTORIAL.uz.md  # Learn step, Uzbek (optional)
│   │       ├── setup.sh        # runs inside VM
│   │       ├── check.sh        # runs inside VM
│   │       ├── hints/1.md, hints/2.md
│   │       └── solution/solve.sh   # used by CI to validate the lab (hidden in UI)
│   └── ...
│
├── vms/                        # VM definitions
│   ├── profiles.yaml           # standard / lite sizes
│   ├── base-cloud-init.yaml    # shared: learner user, devlab SSH key, base packages, check lib
│   └── lab1.yaml, web1.yaml, ...   # per-VM: size, extra cloud-init
│
├── vm-lib/                     # bash helpers copied into every VM at /opt/devlab/lib/
│   └── check.sh                # pass/fail helpers for check scripts
│
├── apps/
│   ├── shop/                   # Spring Boot demo app (own pom.xml, not a module of the parent build)
│   ├── go-hello/
│   ├── py-hello/
│   └── django-blog/
│
├── packaging/                  # jpackage resources: icons, WiX overrides, scripts
└── .github/workflows/
    ├── build.yml               # PR: build + unit tests + lab lint
    ├── labs-e2e.yml            # nightly/manual/lab PRs: run labs end-to-end in real VMs
    ├── release.yml             # tag: build installers per OS, publish release
    └── apps-release.yml        # tag apps-v*: build and publish the demo app artifacts
```

`.gitattributes` (required — Windows Git otherwise converts scripts to CRLF and bash breaks with `$'\r': command not found`):
```
*.sh    text eol=lf
*.yaml  text eol=lf
*.yml   text eol=lf
*.md    text eol=lf
*.conf  text eol=lf
*.cfg   text eol=lf
```

Java base package: `dev.devlab` (rename together with the project name).

---

## 6. Lab format (the contract between content and engine)

### 6.1 `labs/course.yaml`
```yaml
modules:
  - id: 1
    dir: 01-foundation
    title: { en: "Foundation", uz: "Poydevor" }
  - id: 2
    dir: 02-vms
    title: { en: "Rented VMs", uz: "VM ijarasi" }
  # ...
```

### 6.2 `lab.yaml`
```yaml
id: 1.4-systemd-service          # must match folder name
module: 1
order: 4
title:
  en: Run the app as a systemd service
  uz: Dasturni systemd servis sifatida ishga tushiring
difficulty: easy                 # easy | medium | hard | boss
minutes: 20                      # estimated time
requires: [1.3-processes]        # soft prerequisite (UI shows a hint, does not block)
profile: standard                # minimum VM profile; "lite" labs work on 8 GB hosts
vms: [lab1]                      # VMs that must be running
setup:
  on: lab1
  script: setup.sh
  timeoutSeconds: 600
check:
  on: lab1
  script: check.sh
  timeoutSeconds: 120
hints: [hints/1.md, hints/2.md]
links:                           # optional: buttons shown in UI when lab is running
  - label: "Open site"
    vm: lb
    port: 80
    path: /
tags: [systemd, journalctl]
```

`setup` and `check` may also be a **list** of `{on, script, timeoutSeconds}` when a lab spans VMs
(decision D14): setup scripts run in list order; every check script runs and the results are
joined; the lab passes only if all of them pass. Example:
```yaml
check:
  - { on: lab1, script: check.sh, timeoutSeconds: 120 }
  - { on: lab2, script: check-lab2.sh, timeoutSeconds: 60 }
```

Validation rules (`LabValidator`, also run in CI):
- `id` matches folder name and the pattern `^\d+\.\d+-[a-z0-9-]+$`.
- All referenced files exist. All VMs in `vms` exist in `vms/`. `setup.on` / `check.on` ∈ `vms`.
- `title.en` required; other languages optional.
- Scripts start with `#!/usr/bin/env bash` and contain no CRLF.
- No two scripts with the same file name on the same VM (they share `/opt/devlab/run/<labId>/`).
- `solution/solve.sh` is required; `solution/solve-<vm>.sh` (optional) must name one of `vms`.

### 6.3 Check script protocol
`check.sh` runs as root inside the VM. It sources the helper library and prints **one line per requirement**:

```
PASS <message>
FAIL <message>
INFO <message>       # optional extra context, shown greyed out
```
Exit code `0` = all passed, anything else = failed. Lines not starting with `PASS`/`FAIL`/`INFO` are ignored by the parser (but saved in the job log).

`vm-lib/check.sh` (installed at `/opt/devlab/lib/check.sh`):
```bash
#!/usr/bin/env bash
DEVLAB_FAILED=0

# check "<message>" '<bash command>'
check() {
  if bash -c "$2" &>/dev/null; then
    echo "PASS $1"
  else
    echo "FAIL $1"
    DEVLAB_FAILED=1
  fi
}

# retry "<message>" <seconds> '<bash command>'  — for things that take time (service restarts)
retry() {
  local msg="$1" secs="$2" cmd="$3"
  for _ in $(seq "$secs"); do
    if bash -c "$cmd" &>/dev/null; then echo "PASS $msg"; return; fi
    sleep 1
  done
  echo "FAIL $msg"; DEVLAB_FAILED=1
}

info() { echo "INFO $*"; }
finish() { exit "$DEVLAB_FAILED"; }
```

Example `check.sh`:
```bash
#!/usr/bin/env bash
source /opt/devlab/lib/check.sh

check "shop.service is enabled"     'systemctl is-enabled shop'
check "app answers on :8080"        'curl -fs localhost:8080/actuator/health'
retry "app comes back after kill -9" 30 \
  'systemctl kill -s KILL shop; sleep 2; curl -fs localhost:8080/actuator/health'
finish
```

### 6.4 Setup script
- Runs as root inside `setup.on` VM before the learner starts.
- Prepares the scenario (install packages, copy demo app, **break things on purpose** for break-fix labs).
- Must be **idempotent** (safe to run twice).
- May reach other lab VMs by name (`/etc/hosts` is synced before setup runs).
- Runs in `/opt/devlab/run/<labId>/`; the lab's optional `files/` folder is copied there as
  `files/` (data for setup: unit files, small programs).
- Expected answers that `check.sh` compares against (random paths, PIDs, checksums) go in
  `/var/lib/devlab/<labId>/`, created with mode `700`, so the learner doesn't see them by accident.
  (Labs that give the learner `sudo` can't hide them from a determined learner; that's fine for
  self-study.)
- Programs the learner must find by name (in `top`, `ps`, `ss`, `lsof`) run under a binary with
  that name, for example a copy of `bash` installed as `/usr/local/bin/cruncher`, not as a
  `#!/usr/bin/env bash` script, which `ps` would show as `bash`.

### 6.5 Solution script
`solution/solve.sh` runs inside the lab's first VM and solves the lab; for multi-VM labs,
`solution/solve-<vm>.sh` then runs on that VM (in `vms` order). Used only by the real-VM test
(`LabCycleVmTest`, reused by `labs-e2e.yml`): `start → check must FAIL → solve → check must PASS`.
Never shown in the UI.

### 6.6 Languages
UI and labs support English (`en`) and Uzbek (`uz`). README files: `README.md` (en, required), `README.uz.md` (optional); the same for `TUTORIAL.md` / `TUTORIAL.uz.md`. UI falls back to English when a translation is missing. UI strings live in Spring `messages.properties` / `messages_uz.properties`.

### 6.7 Tutorial (`TUTORIAL.md`, decision D18)
The lesson opens on **Learn** (this file), then **Practice** (`README.md`). Written in simple words
for someone who has never seen the topic; it teaches every command the task needs without giving
the answer away. Plain Markdown plus:
- Each `## ` heading starts a **step** (one card on screen); text before the first one is the intro.
- Run and quiz blocks start at the beginning of a line (not inside a list or quote).
- A ` ```run ` block holds one command (no control characters); the UI shows a **Run** button that types it into the lab
  terminal and presses Enter.
- A ` ```quiz ` block: question line(s), then 2–5 options `- [x]` (right, exactly one) / `- [ ]`,
  then an optional `> why` line shown after the right answer.
- A table with exactly two columns ("Command | What it does") is shown as a command list: the
  header row is dropped, so the first column should be the thing and the second its meaning.
  Wider tables stay tables.

~~~markdown
## Where am I?
`pwd` prints the folder you are in.
```run
pwd
```
```quiz
What does `pwd` show?
- [x] The folder you are in
- [ ] Your password
> pwd = "print working directory".
```
~~~
`TUTORIAL.md` is required (every lab has one); `devlab lint` checks the run and quiz blocks and
that there is at least one step.

---

## 7. VM definitions

### 7.1 `vms/profiles.yaml`
```yaml
standard: { cpus: 2, memory: 2G, disk: 15G }
lite:     { cpus: 1, memory: 1G, disk: 10G }
big:      { cpus: 4, memory: 6G, disk: 30G }   # the size of the gitlab VM (5.6)
```
The user picks `standard` or `lite` in Settings (default chosen by `doctor` from host RAM: <12 GB → lite). VMs can override with their own sizes.

### 7.2 Per-VM file (`vms/web1.yaml`)
```yaml
name: web1
image: "24.04"
size: standard            # profile name, or explicit { cpus, memory, disk }
cloudInit: [base-cloud-init.yaml]   # merged in order; add VM-specific files if needed
```

### 7.3 Base cloud-init must
- Create user `learner` with passwordless sudo, bash shell.
- Add devlab's SSH public key to `learner` and `root` (root login only by key; devlab uses root for setup/check, learner terminal logs in as `learner`).
- Install base packages: `curl`, `jq`, `vim`, `nano`, `net-tools`, `dnsutils`, `tcpdump`, `htop`, `tree`, `unzip`. Through `devlab_apt_base` (`vm-lib/apt.sh`), not cloud-init's `packages`: it tries again when Ubuntu's servers are in the middle of an update, and doesn't upgrade what the image has. `set -e` at the start of `runcmd` makes every failed step fail the first boot.
- Install the `vm-lib/` helpers (`check.sh`, `shop.sh`, `apt.sh`, `apps.sh`, `postgres.sh`, `docker.sh`, from Module 4 `k8s.sh`, from Module 5 `gitea.sh`, `guard.sh`, `hello-repo.sh`, `jenkins.sh`, `gitlab.sh`, from Module 7 `mon.sh`, from Module 8 `sec.sh`, `sectools.sh` and `peer.sh`; for the Capstone `tofu.sh`, `capstone.sh`; for Module 6 `cloud.sh`) in `/opt/devlab/lib/`.
- Set a friendly prompt showing the VM name.

VM names in Multipass are prefixed to avoid clashes with the user's own VMs: `devlab-web1`. Inside VMs, hostnames are plain (`web1`).

### 7.4 VMs per module
| Module | VMs | Size | Extra cloud-init |
|---|---|---|---|
| 1 | `lab1`, `lab2` | `standard` (follows Settings) | — |
| 2 | `lb`, `web1`, `web2`, `db` | `standard` (follows Settings), at most 3 per lab (D19) | `web-cache-cloud-init.yaml`, `lb-cache-cloud-init.yaml`, `db-cache-cloud-init.yaml`: pre-download the module's packages into the apt cache, so they are part of `clean` (D21); also Module 8's `nmap`, `fail2ban`, `wireguard-tools` (D60), and on the web VMs `redis-server` (8.2) |
| 3 | `docker` | fixed `{ cpus: 2, memory: 2G, disk: 20G }` on both profiles (D26) | `docker-cloud-init.yaml`: Docker Engine from Docker's apt repo, pinned (D27), and the module's base images pre-pulled by digest (D28), so both are part of `clean` |
| 4 | `k8s` | fixed `{ cpus: 4, memory: 4G, disk: 25G }` on both profiles (D34) | `k8s-cloud-init.yaml`: Docker Engine (D27), k3d + kubectl, a three-node cluster (D35, D36) and a local registry holding every image the labs use (D37), all part of `clean` |
| 5 | `ci` | fixed `{ cpus: 4, memory: 4G, disk: 25G }` on both profiles (D44) | `ci-cloud-init.yaml`: Gitea with Gitea Actions and its runner (D43, D46), Docker Engine (D27), Go, a one-node k3d cluster, and Jenkins (started only by 5.5), all part of `clean`; for Module 8 (8.5–8.7) Trivy with its pinned database, gitleaks, SOPS, `age` and two old base images (`vm-lib/sectools.sh`, D60, D61, D65) |
| 5 | `gitlab` (5.6 only) | fixed `{ cpus: 4, memory: 6G, disk: 30G }` (D45) | `gitlab-cloud-init.yaml`: GitLab CE set up for little memory, GitLab Runner, Go, and the service `hello` that 5.6 deploys to |
| 6 | `cloud` (plan: `docs/plans/m13-module6.md`) | fixed `{ cpus: 2, memory: 3G, disk: 20G }` on both profiles (D83; first boot measured: about 5 min, 1.0 GB, 5.5 GB of disk) | `cloud-cloud-init.yaml`: Docker Engine (D27), Floci and floci-gcp pinned by digest, one machine image of our own (D85), PostgreSQL's image, the AWS CLI, OpenTofu with the providers `aws` and `google` (D84), all part of `clean` |
| 7 | `mon` | fixed `{ cpus: 4, memory: 4G, disk: 25G }` on both profiles (D52) | `mon-cloud-init.yaml`: Prometheus, Alertmanager, node_exporter, Loki, Alloy and Grafana, with the smallest configuration that starts (D53), shop with PostgreSQL and nginx, and `customers` (D55). Lab 7.1 uses `k8s` |
| 8 | `sec` (8.3, 8.4; plan: `docs/plans/m11-module8.md`) | fixed `{ cpus: 2, memory: 2G, disk: 20G }` on both profiles (D58) | `sec-cloud-init.yaml`: Docker Engine (D27), OWASP Juice Shop pinned by digest with no outbound traffic, behind the guard (D51), nginx, PostgreSQL, Java 21 JDK + Maven with shop's dependencies, all part of `clean`. 8.1, 8.2, 8.8 use `lb`, `web1`, `db`; 8.5–8.7 use `ci` |
| 9 | `cap` (plan: `docs/plans/m12-capstone.md`) | fixed `{ cpus: 4, memory: 4G, disk: 25G }` on both profiles (D69; size confirmed by the spike) | `cap-cloud-init.yaml`: as `ci` without Go and Jenkins, plus Java 21 JDK + Maven with shop's dependencies, OpenTofu with its provider mirror (D71), and the images of Java, PostgreSQL, Prometheus and Alertmanager (D76), all part of `clean` |

Setup installs packages with `devlab_apt_install` (`vm-lib/apt.sh`): from the cache when it is
there, otherwise a normal download. Learners still type `apt install` where installing is the
lesson (nginx, PostgreSQL, dnsmasq, restic).

---

## 8. Core engine (devlab-core)

### 8.1 Main interfaces
```java
public interface LabEngine {
    Course course();                                   // modules + lab summaries + progress
    LabDetail lab(String labId, Locale locale);        // rendered README, hints count, status
    Job start(String labId);                           // async
    Job reset(String labId);                           // async
    CheckReport check(String labId);                   // sync, bounded by timeout
    String hint(String labId, int index, Locale locale);
    ShellSession openShell(String vmName, ShellSize size);
    DoctorReport doctor();
    List<VmStatus> vms();
    Job stopAll();
}

public interface VmProvider {                          // MultipassProvider is the only impl for now
    List<VmStatus> list();
    void launch(VmSpec spec, Path cloudInit, LogSink log);
    void start(String name, LogSink log);
    void stop(String name, LogSink log);
    void delete(String name, LogSink log);             // delete + purge
    boolean supportsSnapshots();
    void snapshot(String name, String snapshot, LogSink log);
    void restore(String name, String snapshot, LogSink log);
    Optional<String> ipv4(String name);
    ProviderInfo info();                               // version, driver
}
```

### 8.2 MultipassProvider
- Calls the `multipass` CLI via `ProcessBuilder`. Always use `--format json` and parse with Jackson.
- Find the binary: `PATH`, then known install locations per OS (`C:\Program Files\Multipass\bin\multipass.exe`, `/usr/local/bin/multipass`, `/snap/bin/multipass`).
- Stream stdout/stderr lines to the `LogSink`.
- Timeouts on every call. Clear error messages ("Multipass is not running — start it from the Start menu").

### 8.3 Start flow (`start(labId)`)
1. Load lab, validate. The log's first line says which VMs the lab uses and about how much memory
   they take for the learner's profile ("This lab uses 3 VMs: lb, web1, web2 (about 3 GB of
   memory)."); Reset starts the same way.
2. Stop running devlab VMs not in `lab.vms`.
3. For each VM in `lab.vms`:
   - missing → (when several are missing: log "Creating VM 2 of 3: web1") `launch` with merged cloud-init (passed on stdin, `--cloud-init -`: snap-confined Multipass on Linux can't read the rendered file under the hidden `~/.devlab`), wait for cloud-init to finish (`cloud-init status --wait` over SSH; when it takes longer than Multipass waits: D93), take snapshot `clean` if supported.
   - exists → start if stopped.
4. Decision D13: each VM holds a marker `/opt/devlab/run/current-lab` (written after setup). If no VM
   was just created and every lab VM's marker is this lab → **resume**: no setup, the learner
   continues where they left off. Otherwise restore every lab VM that wasn't just created to `clean`
   (or recreate it), so the lab always starts on clean VMs.
5. Sync `/etc/hosts` in all lab VMs (`HostsFileSync`).
6. Unless resuming: copy `vm-lib/` to every lab VM and each setup script to `/opt/devlab/run/<labId>/`
   on its VM, run them as root in order, stream output; then write the marker on every lab VM.
7. Mark lab `IN_PROGRESS` in progress store.

### 8.4 Reset flow
- Snapshots supported → stop VM, restore `clean`, start, then run start flow from step 5 (always
  with setup).
- Not supported → delete + relaunch (slower; show a warning with expected time).

### 8.5 Check flow
- Copy `check.sh` to `check.on`, run as root with timeout, parse `PASS/FAIL/INFO` lines into `CheckReport`.
- If devlab can't reach a check VM over SSH (a learner's firewall, sshd or resolver change can lock
  it out), that script gives one FAIL item saying so and how to recover (undo it, or Reset); the
  other VMs' results are kept and the report fails (exit code 255). No error page.
- All PASS and exit 0 → mark lab `COMPLETED` with timestamp.

### 8.6 Jobs
- Long operations return a `Job { id, labId, type, status, startedAt }` immediately and run on a bounded executor.
- Log lines go to an in-memory ring buffer per job + `~/.devlab/logs/<jobId>.log`.
- Only **one VM-mutating job at a time** (start/reset/stopAll). A second request returns HTTP 409 with the running job id.

### 8.7 SSH
- `SshKeyManager`: on first run, generate an ed25519 key pair in `~/.devlab/ssh/` (OpenSSH format). Public key goes into cloud-init.
- `SshClientService`: one MINA `SshClient`, sessions per VM, host key verification relaxed for devlab VMs only (they are recreated often) — keep a known_hosts per VM name and replace it on relaunch.
- `RemoteExec`: run command, stream output, return exit code.
- `ShellSession`: PTY shell (`xterm-256color`), resize support, as user `learner`.

### 8.8 Progress store
`~/.devlab/progress.json`:
```json
{
  "version": 1,
  "labs": {
    "1.4-systemd-service": { "status": "COMPLETED", "startedAt": "...", "completedAt": "...", "checks": 3, "hintsUsed": 1 }
  }
}
```
Write atomically (temp file + rename).

### 8.9 Doctor
Checks and reports with a fix message each:
- Multipass installed + version (≥ 1.17 recommended on Windows), daemon reachable, driver.
- Host RAM (≥ 8 GB required, ≥ 16 GB recommended), CPU cores (≥ 4 recommended), free disk (≥ 30 GB).
- Virtualization available (inferred from Multipass errors).
- SSH key present.
Returns per-OS install instructions (link to official Multipass download page; `brew install --cask multipass` on macOS; `sudo snap install multipass` on Linux).

### 8.10 Data directory
`~/.devlab/` (Windows: `%USERPROFILE%\.devlab\`)
```
config.yaml       # profile (standard/lite), language, theme, mode, port
progress.json
ssh/id_ed25519, ssh/id_ed25519.pub, ssh/known_hosts/
logs/
cloud-init/       # rendered cloud-init files per VM
```

---

## 9. Web app (devlab-app)

### 9.1 Screens
Look: "Terminal first" (`docs/plans/terminal-first.md` has the spec, tokens and decisions; being
rolled out in five steps, all done). Four colour themes (Plum, Forest, Ocean, Mono), each light and dark;
the learner picks theme and "Light or dark" (default: same as the computer) in Settings. The
terminal stays dark in both modes. Colours use CSS `light-dark()`, so the UI needs Chrome/Edge 123+,
Firefox 120+ or Safari 17.5+. Fonts are Geist and Geist Mono, self-hosted in
`static/vendor/fonts` (the CSP allows only `font-src 'self'`; devlab never calls Google Fonts).
Every page has the same 64px header (the lab view gets its own top bar in terminal-first step 4):
the "devlab" wordmark and the nav (Course, VMs, Setup, Settings), the current page marked with
`aria-current="page"`.

1. **Setup** (`/setup`) — a summary card (ready, or what blocks a lab) with the recommended VM size and "Go to the course"; below it each doctor check as a row with a coloured ✓/!/✗ badge and its fix underneath. Shown automatically when doctor has blocking failures.
2. **Course map** (`/`) — one column. The hero is the lab to do now (the in-progress lab started most recently, else the first not started; "all done" when finished): its title as the page heading, a sentence from real state ("Lab 1.2 in Foundation." from the server; where the learner is in the lesson, added by app.js from the progress the lab view saves in the browser; whether its VMs run, from `GET /course/hero-machine?lab=` loaded by HTMX so the page never waits for Multipass), one primary button whose text follows that state (key `p` opens it, ignored while typing) and "Review lesson" (`/labs/{id}?tab=learn`). Below, each module opens and closes (`details`/`summary`, so it works without JS): the module of the lab to do now starts open, the others closed (all open when every lab is done), and the learner's own open/close choice is remembered per module in the browser, but the module of the lab to do now (and one linked to as `/#module-<id>`) always opens. Each module: name and "x of y done", then its labs as rows (status dot, number, title, "Easy, 15 min"); the current lab's row is highlighted; a module with more than five labs shows five and a "{n} more labs" button.
3. **Lesson** (`/labs/{id}`) — full window height, no site header:
   - Top bar: breadcrumb ("devlab" / module / lab number and title, the title is the h1), the
     machine status (dot and "lab1 10.97.0.248", "lab1 stopped" or "working…" while a job runs; a
     "lab1 | lab2" switch on two-VM labs picks the terminal and the VM shown), `links` as text links
     while their VM runs, then **Reset**, **Check** and **Start machine** ("Start machines" for two).
   - Terminal (xterm, Geist Mono 15px, colours from the colour theme, always dark) fills the rest;
     before Start it says the lab machine is off. Start/Reset show their live log (SSE) above it.
   - Lesson panel on the right (`<aside>`): a Learn / Practice segmented control and "Step n of
     total"; **Learn** is the tutorial one step at a time (Run buttons, quizzes, two-column tables
     as a command list; 6.7) with Back / Next / Go to practice in the panel footer; **Practice** is
     the README, a tip linking recommended labs, hints revealed one by one and check results. A lab
     opens on Learn the first time (Practice if already started), then on the tab the learner last
     used (`?tab=` overrides once); a lab without a tutorial shows Practice only. Learn gets a ✓ once
     its last step was reached.
   - A resize handle between terminal and panel (drag, or ←/→, Home/End when focused; Enter or
     double-click resets) sets the panel width, 320px to 60% of the row, remembered for all labs.
   - Under ~1000px the terminal goes on top (420px) and the panel below at full width (no handle).
4. **VMs** (`/vms`) — devlab VMs in a table with name, state (a status dot and the translated state) and IP; Stop all.
5. **Settings** (`/settings`) — profile, language, colour theme and light/dark as selectable cards that save on click (theme and light/dark apply at once, a language change reloads the page; the Save button shows only without JavaScript), data folder path, and "delete all devlab VMs" in a separate danger card.

### 9.2 Endpoints (HTMX returns HTML fragments; JSON variants under `/api/` for the CLI)
| Method | Path | Purpose |
|---|---|---|
| GET | `/` | Course map |
| GET | `/course/hero-machine?lab={id}` | Course hero's machine sentence (fragment, loaded by HTMX) |
| GET | `/labs/{id}` | Lesson page; `?tab=learn` or `?tab=practice` opens that tab |
| POST | `/labs/{id}/start` | Start job → returns log panel fragment |
| POST | `/labs/{id}/reset` | Reset job → log panel fragment |
| POST | `/labs/{id}/check` | Run check → results fragment |
| GET | `/labs/{id}/hints/{n}` | Hint fragment |
| GET | `/jobs/{jobId}/events` | SSE log stream (`log`, `status`, `done` events) |
| GET | `/vms` | VM list page |
| POST | `/vms/stop-all` | Stop all job |
| GET | `/setup` | Doctor page |
| GET/POST | `/settings` | Settings |
| WS | `/ws/terminal?vm={name}&cols=&rows=` | Terminal stream |
| GET | `/api/course`, `/api/labs/{id}`, `/api/labs/{id}/hints/{n}` (Markdown), `/api/vms`, `/api/doctor` | JSON for CLI |
| GET | `/api/jobs/{id}?from=N` | Job status + log lines from absolute line `N`; the CLI polls with the returned `next` |
| POST | `/api/labs/{id}/start` \| `/reset`, `/api/vms/stop-all` | `202` + job; `409` + `jobId` if a VM job already runs |
| POST | `/api/labs/{id}/check` | Check report |
| POST | `/api/login-code` | A single-use browser login code (9.4) |
| POST | `/api/quit` | Stop the app (`devlab quit`); VMs keep running |

`/api/**` accepts only `Authorization: Bearer <master token>`; errors are RFC 9457 problem details,
never stack traces.

### 9.3 Terminal WebSocket protocol
- Client → server: binary/text frames = keystrokes; JSON control message `{"type":"resize","cols":120,"rows":32}`.
- Server → client: raw terminal output bytes.
- On WS close → close SSH channel. On SSH close → close WS with a reason; UI shows "Session ended — reconnect".
- One terminal per (browser tab, VM). Reconnect button.

### 9.4 Security (must-have, not optional)
- Bind to **`127.0.0.1` only**. Never `0.0.0.0`. Port 7777 by default, next free port if busy.
  - Enforced in code by `LoopbackOnlyCustomizer`: the embedded server is always bound to `127.0.0.1`, whatever `server.address` says in config, env vars or command-line flags.
- On startup, generate three random 32-byte secrets: the **master token** (`session.json`; CLI Bearer, the only credential `/api/**` accepts), a separate **cookie secret**, and **single-use login codes** (valid 5 minutes). The browser is opened at `http://127.0.0.1:7777/?token=<login code>`; the code is exchanged for an `HttpOnly`, `SameSite=Strict` cookie, then removed from the URL by redirect. A used code is worthless, which matters because a browser's command line is readable by other local users on Linux and the URL stays in its history. A second launch asks the running instance for a new code (`POST /api/login-code` with the master token).
- Every request (including WebSocket handshake) requires the cookie, except static assets. Public paths are matched on the container-normalized servlet path, never the raw URI.
- Every response carries `Content-Security-Policy` (scripts only from devlab itself, no inline or eval'd JavaScript, `frame-ancestors 'none'`), `X-Frame-Options: DENY`, `X-Content-Type-Options: nosniff`. Browsers treat all ports of 127.0.0.1 as one site, so framing protection matters even with `SameSite=Strict`.
- Residual risk, accepted: cookies are not port-scoped, so the browser also sends the session cookie to other web servers on 127.0.0.1 while devlab runs. The cookie can drive the UI but is refused on `/api/**` (Bearer master token only), and it changes on every start.
- **Host header check:** reject requests whose `Host` is not `127.0.0.1:<port>` or `localhost:<port>` (blocks DNS-rebinding attacks).
- **Origin check** on WebSocket and all POST requests.
- CLI reads the token from `~/.devlab/session.json` (`{port, token, pid}`, file readable only by the user; written when the server is listening, deleted on clean shutdown).
- The token is never logged: the startup URL is printed to the console only, never to `app.log`.
- WebSocket handshakes are GETs, so the Origin filter doesn't cover them: `TerminalHandshakeInterceptor` requires the cookie **and** a local Origin (blocks cross-site WebSocket hijacking), and answers 403 otherwise.
- Lab Markdown is rendered with raw HTML escaped and unsafe link schemes removed (commonmark `escapeHtml` + `sanitizeUrls`).
- Servers inside a VM with a login that everybody knows refuse foreign host names too (D51).
- No lab script ever runs on the host. No `sudo` on the host, ever.

### 9.5 Startup behavior
- Double-click app → Spring Boot starts → opens default browser (`Desktop.browse`, with a fallback to printing the URL).
- If an instance is already running (port + session file), just open the browser to it and exit.
- Tray icon: out of scope for v0.1.

---

## 10. CLI (devlab-cli)

Thin picocli client. Talks to the running app over HTTP (`/api/...`). If the app isn't running, it starts it in the background (headless, no browser) and waits for readiness. `devlab` with no command is `devlab ui` (D16). Lab ids may be shortened to their number (`1.4`). Exit codes: 0 OK / lab solved, 1 not solved yet (or doctor/lint problems), 2 bad command line or unknown lab, 3 app unreachable or job failed.

```
devlab ui                 # start app (if needed) and open browser
devlab doctor
devlab list
devlab start 1.4
devlab check 1.4
devlab reset 1.4
devlab hint 1.4
devlab vms
devlab stop-all
devlab quit               # stop the app (it has no window when the CLI started it)
devlab lint labs/         # validate lab folders (used by contributors + CI, runs without the app)
```
Packaged in the same installer; the installer adds `devlab` to PATH where the OS allows it.

---

## 11. Demo app: `apps/shop`

A small Spring Boot app that learners deploy across the modules.

- Stack: Spring Boot, Spring Web, Spring Data JPA, PostgreSQL, Redis (cache), Actuator, Micrometer Prometheus registry, JSON logging (logstash encoder or Spring Boot structured logging).
- Domain: products + orders (keep it tiny: 2 entities, ~6 endpoints).
- Config only through env vars (`DB_URL`, `DB_USER`, `DB_PASSWORD`, `REDIS_HOST`, `CHAOS_ENABLED`, `LOG_FORMAT`, `LOG_REQUESTS`, `SERVER_PORT`) — 12-factor, so it works on VMs, Docker, K8s unchanged.
- Health: `/actuator/health` (liveness + readiness groups), metrics: `/actuator/prometheus`, from `apps-v0.6.0` with buckets for the request duration.
- Logs: JSON (ECS) by default, `LOG_FORMAT=plain` for text. From `apps-v0.6.0`: the reason of every refused request, and with `LOG_REQUESTS=true` one line per request with `method`, `path`, `status`, `durationMs` and `requestId` (from `X-Request-Id`, or made by shop; sent back in the same header); the id is on every line of that request (D54).
- **Chaos endpoints** (only active when `CHAOS_ENABLED=true`):
  - `POST /chaos/slow?ms=2000` — add latency to all requests
  - `POST /chaos/errors?percent=30` — fail a % of requests with 500 (from `apps-v0.6.0` counted in the metrics under the path they hit)
  - `POST /chaos/leak?mb=50` — allocate and keep memory
  - `POST /chaos/cpu?seconds=60` — burn CPU (for autoscaling labs)
  - `POST /chaos/crash` — `System.exit(1)`
  - `POST /chaos/reset` — turn everything off
- Release artifacts: `shop.jar` on GitHub Releases. No published image: it would carry Java and Ubuntu, which devlab doesn't redistribute (§4, D38); labs build `shop:1.0` from the jar inside the VM. Labs download pre-built artifacts unless the lab is about building.

Small apps:
- `go-hello`: net/http, `/` and `/health`, listens on `HOST:PORT` from env (`PORT` defaults to 8080, empty `HOST` = every interface). From `apps-v0.4.0` an optional `APP_VERSION` shows up in `/`, so a rollout is visible (D38). Pre-built binaries for amd64/arm64 on releases.
- `py-hello`: Flask, `/` and `/health`, served with gunicorn. Released as `py-hello.tar.gz` (`app.py` + `requirements.txt`); VMs run it with Ubuntu's `python3-flask` + `gunicorn`, no PyPI (D22).
- `django-blog`: Django 5.2 LTS, one `Post` model, SQLite in `DATA_DIR`, gunicorn, settings only from env, `/health`, hash-pinned `requirements.txt` (D29). Released as a source tarball in `apps-v0.3.0` with SHA-256; it is built into an image inside the VM, so `pip` uses PyPI there (Module 3 only).
- `shop-src.tar.gz` (from `apps-v0.3.0`): shop's `pom.xml` + `src/main`, for the one lab that builds shop from source (3.5, D30). The other Module 3 labs package the released `shop.jar` (pinned to `apps-v0.1.0`).

---

## 12. Packaging & releases

### 12.1 Installers (jlink + jpackage)
- `jlink` builds a trimmed runtime with only the modules we need (`jdeps` to find them).
- `jpackage` per OS:
  - Windows: `.msi` (WiX Toolset required on the build machine) + portable `.zip` (app-image).
  - macOS: `.dmg` for arm64 and x64 (separate builds) + portable `.zip`.
  - Linux: `.deb` + `.tar.gz` (app-image). (`.rpm` later.)
- App name `devlab`, desktop/start-menu shortcut, icon in `packaging/` (default jpackage icon in v0.1).
- How (D16): `packaging/package.sh` builds a jlink runtime (`packaging/modules.txt`, from `jdeps`) and
  one app image: launcher `devlab` = the CLI (`devlab-cli.jar`), plus `devlab-app.jar` and
  `content/` (`labs/`, `vms/`, `vm-lib/`) in the app folder, passed as `-Ddevlab.app-dir=$APPDIR`.
  On Windows `devlab` is a console launcher and a second launcher `devlab-ui` (no console, runs
  `devlab ui`) gets the Start menu and desktop shortcuts. `packaging/smoke-test.sh` starts the
  packaged CLI, which starts the packaged app, lists the labs and quits.
- PATH in v0.1: the README shows the one-line step per OS (installers don't change PATH yet).
- macOS bundles can't carry a version starting with 0: while devlab is 0.x the bundle's internal
  version is `1.<minor>.<patch>`; file names and `devlab --version` show the real version.
- Code signing: **not in v0.1.** README documents the Windows SmartScreen ("More info → Run anyway") and macOS ("Right click → Open") steps. Signing is a later milestone.

### 12.2 GitHub Actions
- `build.yml` (on PR + main): `mvn -B verify` on ubuntu; lab lint (`devlab lint labs/` + `shellcheck` on all `*.sh`); fail on CRLF in scripts.
- `labs-e2e.yml` (nightly, manual, and on PRs touching labs/vms/vm-lib/the engine): on a GitHub-hosted `ubuntu-24.04` runner with KVM (D17), Multipass from snap, run every lab: `start → check (expect FAIL) → solve.sh → check (expect PASS)`. One job per module (D23), in parallel: a PR that only touches one module's labs runs that module's job; engine, `vms/`, `vm-lib/` and workflow changes run all modules, except VMs and helpers that only some modules use (`OWNED` in `labs-e2e-modules.py`); nightly runs all. Jobs with several VMs first free runner disk. A per-lab result table goes to each job's summary.
- `release.yml` (on tag `v*`; also on PRs that touch packaging, and by hand, without publishing): matrix `windows-2025`, `macos-15` (arm64), `macos-15-intel`, `ubuntu-24.04` → build installers → smoke test → attach to a GitHub Release with checksums (`SHA256SUMS`).
- `apps-release.yml` (on tag `apps-v*`): build the demo app artifacts (`shop.jar`, go-hello binaries, source tarballs) → GitHub Release with `SHA256SUMS`.

### 12.3 Versioning
- SemVer. `lab.yaml` has an implicit format version through `course.yaml: formatVersion: 1`. The engine refuses unknown major format versions with a clear message.

---

## 13. Lab list

`(B)` = boss fight / break-fix. Modules 1 to 4 are fully specified (v0.1 to v0.4); later modules are outlines to be refined when we reach them.

### Module 1 — Foundation (v0.1)
| ID | Task | Check verifies |
|---|---|---|
| 1.1-shell-basics | Navigate, create a project folder structure, find files by name/size | Expected dirs/files exist with correct content |
| 1.2-disk-full | Disk is "full": find what's eating space and clean it safely | Hidden backup gone, `/data/app/logs/app.log` and uploads unchanged, `/data` < 60% used (a separate 300 MB loop disk) |
| 1.3-users-permissions | Create users/groups, shared folder with correct permissions | `id`, `stat` modes, group membership, setgid on shared dir |
| 1.4-processes | Find and stop a runaway CPU process; find who holds a file | Process gone, learner wrote PID to answer file |
| 1.5-bash-backup-script | Write `backup.sh` with args, validation, exit codes, timestamped archive | Script runs with good/bad args, correct exit codes, archive valid |
| 1.6-systemd-service | Run `shop.jar` as a systemd service, auto-restart, start on boot | Enabled (start at boot; no real reboot in the check), active, runs as `shop`, health UP, survives `kill -9` |
| 1.7-journalctl-fix (B) | Service is broken by setup; fix using only logs | Service active and stays up, health endpoint OK, same jar and user |
| 1.8-ports-and-firewall | Find which process uses a port; open/close ports with ufw | Correct answers file, ufw rules as required, curl from `lab2` works/blocked |
| 1.9-two-machines-talk | `lab1` and `lab2`: DNS names, ping, curl, capture an HTTP request with tcpdump | `/tmp/capture.pcap` contains `GET /hello.txt` from lab2's IP; `answers/lab2-ip.txt` right |

### Module 2 — Rented VMs (v0.2; plan: `docs/plans/m6-module2.md`)
VMs `lb`, `web1`, `web2`, `db` (D19), at most three running per lab. DNS names served by lab DNS end
in `lab.internal`. A check that changes state (stops a service, adds a firewall rule, runs the
learner's script) restores it in a `trap`.

| ID | VMs | Task | Check verifies |
|---|---|---|---|
| 2.1-nginx-static-site | web1 | Install nginx; publish a site from `/var/www/acme` as the default site with a custom 404; remove the stock site | Pages equal the sources, `/missing` gives the custom 404, stock page gone, root not the home dir, works on web1's own address |
| 2.2-reverse-proxy-shop | web1 | Proxy `:80` → shop with `Host`/`X-Real-IP`/`X-Forwarded-*`; shop on 127.0.0.1 only; maintenance page for 502–504 | Products via :80; :8080 only on loopback; `nginx -t` OK; the request nginx sends to shop carries the four headers; with shop stopped (by the check) the maintenance page shows |
| 2.3-dns-dnsmasq | lb, web1 | dnsmasq on lb serves `lab.internal` from `/etc/hosts` (+ `shop.lab.internal` alias); web1 sends `~lab.internal` to lb | `dig @lb` answers, unknown names NXDOMAIN (not forwarded); systemd-resolved keeps `127.0.0.53`; web1 resolves both names through lb's DNS (seen with tcpdump) and reaches the lb page by name |
| 2.4-apps-behind-nginx | web1 | systemd units for go-hello (:9001) and py-hello/gunicorn (:9002), not root, loopback only, restart on failure; two nginx server blocks by name | Units enabled + active, not root, 127.0.0.1 only; each name reaches its app, other names neither; back within 15 s after `kill -9` |
| 2.5-backups-restic | web1 | restic repo with a mode-600 password file; `backup.sh` with a `forget` policy; cron 02:30; restore a lost file from an old repo | Password file mode 600; cron entry (root, 02:30); `backup.sh` under a bare cron env (on a copy of the repo) makes a snapshot that restores a fresh marker byte-for-byte, runs `forget --keep-daily 7 --keep-weekly 4` + prune, and exits non-zero when the repo is gone; restored file's SHA-256 |
| 2.6-snapshot-rollback | web1 | LVM snapshot before a risky "upgrade", see it break, roll back with `lvconvert --merge` (D20) | The snapshot existed when the upgrade ran; data matches the original checksums; self-check passes; mounted from `vgdata/app`; snapshot merged, and the files are the originals (inode + ctime), not copies |
| 2.7-postgres-remote | db, web1 | Install PostgreSQL on db; role + database `shop`; listen on the network; `pg_hba` allows only web1 (`scram-sha-256`); restart the shop, which gave up while there was no database | `psql` from web1 works with SCRAM, a wrong password is refused; shop readiness UP and its connections go to db; no `trust` rule, no rule open to every address or a whole network, and logins from db's own address are refused with and without SSL; schema created by shop (Flyway) |
| 2.8-restore-dropped-table (B) | db | `orders` was dropped and the newest dump is truncated: restore only `orders` (with identity, sequence value, keys) from the last good dump | `orders` rows + checksum = good dump; PK/FK present; the role `shop` can insert a new order (rolled back); products added after the dump kept; `products` not recreated (same OID) |
| 2.9-deploy-rollback | web1 | Write `deploy <version>`: refuse unknown versions, atomic symlink switch, health check, automatic rollback, a log line per attempt | Run as root from a known release: good release → 0, `current` → it and its program runs (`/proc/PID/exe`); broken (runs, but `/health` 503) → non-zero within 90 s, back on the release `current` pointed to (from 1.1.0 and from 1.0.0), still a symlink, restarted; unknown or no version → nothing changed, no restart; `current` never missing (strace: no unlink or rename-away of it); a log line per attempt |
| 2.10-load-balancer | lb, web1, web2 | nginx upstream over web1 + web2 that fails over fast, also when a backend goes silent | web2's app enabled; both backends get traffic; with web1 blocked by REJECT, 10/10 succeed; web1 used again within 30 s; blocked by DROP, 10/10 succeed, each in < 3 s |
| 2.11-harden-ssh-firewall | lb, web1, web2 | Harden the effective sshd settings past a "legacy" drop-in (root stays key-only, D24); ufw default deny; 8080 only from lb | `sshd -T` values on every VM, and the running sshd offers only `publickey`; ufw active, at boot, default deny; from lb the backends answer on 8080 and 22, a test port on web1/web2 doesn't; between web1/web2 8080 blocked; from web1/web2 lb answers on 22 + 80 and still balances |
| 2.12-site-down-3am (B) | lb, web1, db | Three faults at once (nginx syntax + wrong upstream port, `MemoryMax=64M` OOM loop, PostgreSQL on localhost only); short postmortem | Products through lb (the same answer as before the outage); shop ready and stable for 20 s, memory limit ≥ 256 MB or none; db on the network and not open to all; data intact (count + checksum, incl. 2 products added after the seed); INFO if no postmortem |

### Module 3 — Docker (v0.3; plan: `docs/plans/m7-module3.md`)
One VM, `docker` (D26), with Docker Engine and the base images already in `clean` (D27, D28);
`learner` is in the `docker` group. Checks read Docker's own state and test the learner's image in
a throwaway container of their own (D31); anything a check creates is removed in a `trap`. The
full per-lab design (setup scenario, every check line) is in the plan.

| ID | VMs | Task | Check verifies |
|---|---|---|---|
| 3.1-run-containers | docker | Run nginx as `web` (8080→80, restart policy, 128 MB / 0.5 CPU limits, named volume with the given page); read two tokens with `docker logs` / `docker exec`; remove `legacy-app` | `docker inspect` values; page via :8080 equals the source and lives in the volume; tokens; `legacy-app` gone |
| 3.2-dockerfile-shop | docker | Dockerfile for the released `shop.jar`: JRE base, non-root, exec-form entrypoint; build `shop:1.0`, run it | JRE base by layers; user not root; the check's own container is healthy, PID 1 is `java`, stops fast on SIGTERM; learner's container serves products |
| 3.3-containerize-django | docker | Dockerfile for django-blog (`python:3.13-slim`, non-root, migrate then `exec gunicorn`, secrets from `--env-file`); `blog-data` volume | No secret/`.env`/database in the image; own container healthy with gunicorn as PID 1, no debug page; data survives a new container on the same volume |
| 3.4-compose-stack | docker | `compose.yaml`: proxy (nginx) + shop + PostgreSQL + Redis, only port 80 published, password from `.env`, healthchecks + `service_healthy`, named volume | Compose project `stack` running and healthy; only :80 published; products through the proxy; PostgreSQL and Redis really used (seen from their side); password not in `compose.yaml` |
| 3.5-multi-stage-shrink | docker | Build `shop:fat` from the given one-stage Dockerfile; write a multi-stage Dockerfile (Maven → JRE) for `shop:slim`; record both sizes | `slim` ≤ half of `fat` and under a cap (numbers from the spike); no build tools or sources in the image; built from `~/shop-src` (setup's token); sizes recorded right |
| 3.6-layer-cache | docker | Reorder django-blog's Dockerfile (requirements before code), add `.dockerignore`; build `blog:fast` | The check rebuilds a copy twice: `pip install` cached after a code change, code layer rebuilt, small build context, no junk in the image |
| 3.7-local-registry | docker | Run `registry:3` on `127.0.0.1:5000` with a volume; push, delete and pull back `localhost:5000/shop:1.0`; read the manifest, name the layer holding the jar | Registry bound to loopback only; API lists `shop:1.0`; manifest matches the local image; layer count and jar layer digest (compressed) right |
| 3.8-fresh-server (B) | docker | Docker was removed: install it from Docker's repo (checked key; `signed-by=` one-line or `Signed-By:` deb822); move the password into `.env`; fix four faults in `~/shopstack/compose.yaml`; stack survives `down`/`up` and reboot | `docker-ce` from `download.docker.com`, apt source tied to a keyring with Docker's fingerprint (one-line or deb822 form; `trusted=yes` / `Trusted: yes` fail), services enabled; stack healthy, only :80, restart policies, password not in the file, `.env` private; an order survives `down`/`up` |

### Module 4 — Kubernetes (v0.4; plan: `docs/plans/m8-module4.md`)
One VM, `k8s` (D34), with a three-node k3d cluster (one control plane, two workers) and all images
already in `clean` (D35–D37). Learners write YAML in `~/k8s/` and apply it with `kubectl`. Checks
read the Kubernetes API and prove behaviour from pods of their own (D40); anything a check creates
is removed in a `trap`. The full per-lab design is in the plan.

| ID | VMs | Task | Check verifies |
|---|---|---|---|
| 4.1-explore-cluster | k8s | Find the control-plane node, version, node count, a token in a pod's log, an annotation on a labelled pod; run a pod `hello` | Answers equal the API's values; pod `hello` Ready with the right image |
| 4.2-deployment-service | k8s | Deployment `hello` (3 replicas, requests and limit) + ClusterIP Service; watch a deleted pod come back | 3 ready replicas; Service answers from several pods; a deleted pod is replaced; `kubectl diff` of the learner's files is clean |
| 4.3-rolling-update | k8s | Roll out 1.1 without downtime; a broken 1.2 stalls; roll back | Strategy; 1.1 everywhere and 1.2 in the history; no failed request during a restart |
| 4.4-probes | k8s | Startup, readiness and liveness probes for shop on the Actuator health groups | Liveness doesn't depend on the database; no failed request during a restart; a frozen JVM leaves the endpoints and is restarted |
| 4.5-config-secrets | k8s | Move shop's and PostgreSQL's settings into a ConfigMap and a Secret | Values come by reference; the password is in no workload or ConfigMap; PostgreSQL really used; an order survives deleting the pods |
| 4.6-autoscaling | k8s | CPU request + `autoscaling/v2` HPA for shop; load it with a k6 Job | HPA sees CPU use; under the check's own load it scales up and the new pod becomes ready |
| 4.7-ingress-gateway | k8s | Ingress for shop; HTTPRoute for hello with a 90/10 canary and a header rule (Traefik) | Each name reaches its app through port 80, others 404; the split and the header rule hold |
| 4.8-share-the-cluster | k8s | Namespaces, ResourceQuota, LimitRange, PodDisruptionBudget; drain a node for maintenance | Over-quota pod refused; defaults applied; PDB; drained node has only DaemonSet pods, `hello` fully ready elsewhere |
| 4.9-break-fix-pack (B) | k8s | Four broken apps in `prod`: CrashLoopBackOff, ImagePullBackOff, wrong selector, Pending | All ready and stable, Services answer, released images, PostgreSQL data intact |

### Module 5 — CI/CD (v0.5; plan: `docs/plans/m9-module5.md`)
One VM, `ci` (D44), with a local **Gitea** server whose Actions use GitHub's workflow syntax (D43), a
runner and a one-node cluster; 5.6 has its own VM, `gitlab` (D45). Every pipeline builds `go-hello`
from the repository `acme/hello` (D47). Checks ask the server's API and push commits of their own,
which they take back in a `trap` (D48). The tutorials of 5.1 to 5.4 end with
"The same on GitHub".

| ID | VMs | Task | Check verifies |
|---|---|---|---|
| 5.1-first-pipeline | ci | Workflow that tests and builds every pull request and `main`; protect `main`; fix a red pull request and merge it | Run on `main` green; the check's failing test turns red and can't be merged, a good change is green; the bug is fixed |
| 5.2-build-push-image | ci | After the tests, only on `main`: build an image, tag it with the commit, push it to the registry with a token from a secret | The newest commit's image is in the registry and answers; none for a pull request or a red test; the token is in no file and no log |
| 5.3-own-runner | ci | Install a runner as a service with its own user and label; run the waiting job | Service enabled, not root, back after a kill; online with the label; the waiting job is done |
| 5.4-staging-production | ci | Deploy to `staging` after each build; a second workflow, started by a person, puts a version on `production` | Staging follows `main`, production doesn't move by itself; after a promotion both run the same digest; an unknown version changes nothing |
| 5.5-jenkins | ci | `Jenkinsfile`: test, build, push with stored credentials, a question before the release | Build green with its stages; a failing test stops it; the password is in no file and no log; the question waits |
| 5.6-gitlab-ci | gitlab | `.gitlab-ci.yml`: test → build → deploy, an artifact, a manual production job, rules for merge requests | Pipeline green and waiting at production; a merge request runs only the tests; a failing test stops it |
| 5.7-push-to-production (B) | ci | Repair a chain with four faults, until `git push` is live on Kubernetes in under 5 minutes | The check's change is live within 5 minutes; its failing test changes nothing |

### Module 6 — AWS & GCP (v0.9, after the Capstone; plan: `docs/plans/m13-module6.md`)
**Owner, 2026-12: simulated locally and free; no cloud account, card or token.** One VM, `cloud` (D83), with an emulator (D81, D82) that
listens only inside it. Learners use the real tools: the `aws` command, and OpenTofu from 6.5 on. Each README says which parts work, which are only
written down and which aren't there (D86); checks try things for real, and first prove that the emulator refuses at all. The real cloud is an
optional extra in words, never checked (D89). Being built, lab by lab: those in `labs/06-cloud` are done. The spike has answered its questions (table in the plan, step 2).

| ID | VMs | Task | Check verifies |
|---|---|---|---|
| 6.1-who-may-do-what | cloud | Stop using the root key: a group that only reads one bucket, a user, a role `deployer` that only this user takes on, with a second factor; take away the leaked key and all rights of `ci-old` | With the learner's own keys: what is allowed works, everything else named in the task is refused, also without the role or the code; nobody else can take on the role (tried by a user of the check with a second factor of its own, and read in the trust policy); the rights to list and read come from the group; `ci-old` has no active key, and no user may do everything |
| 6.2-first-server | cloud | A launch template with user data and a security group: the app for everybody, SSH only from one machine | The server answers, and so does a machine that the check starts from the template, without a hand; both reachable at 8080 from everywhere, over SSH from `office` with the learner's key, and not from `visitor`; no other rule in their groups; no key or password in the user data, in no version of the template |
| 6.3-files-without-keys | cloud | Close a public bucket, bring a deleted file back from its old version, switch versions on again, let the server read with its role instead of a key, hand out one file by a link | A stranger is refused; the file equals the original; the role reads only its part; the old key is refused |
| 6.4-managed-database | cloud | An RDS PostgreSQL for the shop; snapshot; after an accident (a script) bring back the table `vouchers`; protect the database from deletion | An order survives a new server; the snapshot can be restored; `vouchers` is back with its key, and the orders made after the snapshot are kept; the database is protected, and the cloud refuses to delete a copy with the same setting; only the shop's servers may reach the database (as written); no password and no key is in the user data, and no stranger reads the settings |
| 6.5-network-in-code | cloud | OpenTofu: a VPC with two zones, a load balancer, an Auto Scaling group; then version 2 | The plan is empty, no part of the network was made by hand, and new machines start as the code says; two machines in two zones answer, both with version 2; one that is taken away is replaced while most requests are still answered; the internet reaches the balancer, and only the balancer the machines (as written) |
| 6.6-the-bill | cloud | Find what nobody uses, in every region, add it up with a made-up price list, delete it, tag the rest | Right answers; everything unused is gone, everything in use untouched (same IDs, attached and running as before); owner tags as in the inventory |
| 6.7-the-same-on-google | cloud | OpenTofu on Google Cloud: a private bucket, a service account that only reads it, the app on Cloud Run | The plan is empty and all parts are in the state; the account's token reads and can't write or read elsewhere; strangers and other accounts can't read; the account has no role in the project; the newest version of the app answers with the right word |
| 6.8-shop-window-down (B) | cloud | The site is down after an evening's change: five faults, repaired in the code; a short note | The site answers, also from a new machine; SSH only for the office, and the servers' port only for the load balancer (as written), leaked key refused, bucket private, the servers' role reads only its settings; the plan is empty, and no policy was added by hand |

Left out, because the emulator only stores them (D87): budget alerts, scaling by load, Multi-AZ, NAT gateways, AI services, Google's instance groups.

### Module 7 — Observability (v0.6; plan: `docs/plans/m10-module7.md`)
One VM, `mon` (D52), with the tools installed as services with the smallest configuration that starts (D53), the shop, and
`customers` who visit it all the time (D55); 7.1 uses the VM `k8s`. Checks ask the tools over their APIs,
compare with what they measured themselves, and cause small incidents that they take back (D56).

| ID | VMs | Task | Check verifies |
|---|---|---|---|
| 7.1-where-logs-go | k8s | A service, a container and a pod are sick: find each reason in its own log; limit the size of Docker's logs and the journal | The three answers; a new container's log and the journal have a limit; the journal still holds what setup wrote |
| 7.2-json-logs | mon | Switch shop to JSON with one line per request; find a customer's failing request and follow its id to the reason | New lines are JSON with a request id; the check's own request is there; the answers match the log |
| 7.3-loki-alloy | mon | Ship shop's journal and nginx's access log to Loki with few labels; answer questions with LogQL | The check's request arrives from both sources; the request id is no label; nothing is lost or doubled after a restart |
| 7.4-prometheus | mon | Run node_exporter as a service on 127.0.0.1; scrape it and shop; answer questions with PromQL | Both targets up; not root, starts at boot; the numbers equal the check's own; a stopped exporter shows as down |
| 7.5-grafana-dashboard | mon | Data source and dashboard from files: requests, errors, p95 duration, JVM memory | A second Grafana with an empty database shows both; each panel's query gives what the check measured |
| 7.6-alerts | mon | Alerts for "shop is down", "too many errors", "disk nearly full"; routed and grouped, quiet for a hiccup | The check's errors arrive as one message and later as resolved; tested with made-up series: silent for a hiccup, "down" and "disk" fire in time |
| 7.7-api-is-slow (B) | mon | "The API is slow": find the causes from dashboards and logs, fix them, write a short report | Fast under the check's load, also after a restart; the causes are gone; the report names them; what only looked strange is untouched |

### Module 8 — Security (v0.7; plan: `docs/plans/m11-module8.md`)
Module 2's `lb`, `web1`, `db` for 8.1, 8.2, 8.8; a new VM `sec` with OWASP Juice Shop for 8.3, 8.4; Module 5's
`ci` for 8.5–8.7. SSH hardening is not repeated (2.11); the "secrets path" up to CI secrets is a recap in
8.7 (3.3, 4.5, 5.2 teach it). Attacks only target lab VMs. Checks prove it by result from another lab VM,
with the check's own commits and random values from setup, and take back what they change.

| ID | VMs | Task | Check verifies |
|---|---|---|---|
| 8.1-private-network | db, web1, lb | WireGuard tunnel db ↔ web1 (10.99.0.1/.2, UDP 51820); PostgreSQL only on localhost and the tunnel, after `wg-quick@wg0` at boot; `pg_hba` only web1's tunnel address; ufw on db | Fresh handshake on both sides (so the keys match); private keys root-only; PostgreSQL listens nowhere else and is ordered after the tunnel; from lb 5432 doesn't answer, also when sent to 10.99.0.1 through db; lb's WireGuard packets don't pass db's firewall (a counter behind every firewall chain); shop's connections come from 10.99.0.2; no direct 5432 connection on web1's card; after restarts of WireGuard, PostgreSQL and shop |
| 8.2-attack-surface | lb, web1 | Scan web1 with nmap from lb, name and close four leftovers on random ports (Redis, the shop's Actuator and Java debug port, a `http.server` share) at the source; fail2ban for sshd: at most 3 tries in 10 minutes, ban at least 1 hour, devlab's address in `ignoreip` | Answers equal setup's random ports and programs (the two Java ports told apart; no other port listed); the check's own scan finds no port but 22 and 8080; nothing planted listens outside loopback after restarts; after a restart of fail2ban, 3 failed logins from lb get it banned for ≥ 1 hour, and devlab's address is ignored |
| 8.3-juice-shop | sec | Five Juice Shop challenges, one per OWASP Top 10:2025 category; flags and categories into a file | Each flag matches this setup's key; categories right; independent of Juice Shop's memory |
| 8.4-fix-shop | sec | A patched shop (only in this VM): prove the SQL injection, fix it in code, rebuild; hide Actuator's `env`/`heapdump` and stack traces; rotate the leaked DB password | Token found; the check's payloads find nothing, normal and apostrophe searches work; only health and prometheus; built from `~/shop-src`; old password refused; after restarts |
| 8.5-trivy-gate | ci | Trivy scan (offline, pinned database) before the push, fail on fixable HIGH/CRITICAL; fix the image | `main` green, its image clean by the check's own scan; the check's commits with an old base and with a hole that is only HIGH are red and push nothing into the registry, under any name |
| 8.6-leaked-secrets | ci | gitleaks on the whole history; list the leaks; rotate them; ignore only the known fake; a gitleaks gate on pull requests | Answers right; old token and password refused; the pipeline pushes `main`'s image as `deployer` with a new token; `main` still takes no direct push and no red `test`; the check's pull requests with a secret (also one removed again later) are red, a clean one green |
| 8.7-sops-age | ci | The cluster's pull secret encrypted with SOPS + age for CI and a teammate; the pipeline decrypts and applies it | Encrypted for both keys; plaintext and private key in no commit or log; the check's new value reaches the cluster through the pipeline; the teammate can decrypt |
| 8.8-security-audit (B) | lb, web1, db | Audit the Module 2 shop against six company rules, fix six weaknesses (short restarts are accepted: there is one web server), write `audit.md` | After restarts of PostgreSQL, sshd on lb, nginx and shop: from lb only 22 of db is open; the stranger's key is refused for root on web1; as `nobody`, no file with the DB password on web1 can be read and no file of a scheduled job on db changed (root's jobs run only files that root owns); db's firewall rules open 5432 to web1 only; through lb no `env` or `heapdump`, however the address is written; SSH takes only keys, on all three, also after a restart. Products through lb and in the database, the nightly backup runs, decoys (exporter, devlab's root key, `learner`'s sudo, public keys) untouched, `audit.md` not empty |

### Capstone (module id 9, v0.8; plan: `docs/plans/m12-capstone.md`)
Shop on Kubernetes, its platform in code (OpenTofu), deployed by CI, monitored with alerts, secrets encrypted, network
locked down. Five labs (D68) on one VM, `cap` (D69); each setup builds the reference end of the lab before, because
Start restores `clean`. Two repositories: `acme/infra` (applied by the learner) and `acme/shop` (delivered by the
pipeline, D74). Checks push commits, cause errors and wait for the page, and take everything back (D78).

| ID | VMs | Task | Check verifies |
|---|---|---|---|
| 9.1-platform-as-code | cap | OpenTofu with encrypted, locked state in Gitea; import a namespace made by hand; pod security, quota, default limits, a narrow login for the pipeline | From a fresh clone the plan is empty; the namespace is the same one, its content still there; every stored version of the state is encrypted, a second run refused while locked; the login may do its job and no more, privileged pods are refused; everything is in the code, and a change by hand is found and repaired by the learner's code |
| 9.2-ship-the-shop | cap | Pipeline: test, build, scan, push, deploy with an encrypted database password; back to the old version when the new one doesn't get ready | The check's change is live within 3 minutes without a failed request; an image with an old package (worst hole HIGH) is stopped before the push; a version that never gets ready is taken back while the old one answers; the pipeline works as `deployer`, and `shop` has no login without an end date; an order survives a new database pod; the password is in no commit, image or log |
| 9.3-lock-it-down | cap | Default-deny NetworkPolicies and the few allowed ways, in code; HTTPS with a certificate of the lab's own CA; only `/` and `/api` from outside | The check's pods reach nothing they shouldn't, the shop still works after new pods; certificate valid with the CA, no products over HTTP; `/actuator` and `/chaos` closed; deleted policies come back from the code |
| 9.4-wake-me-up | cap | Prometheus and Alertmanager in the cluster watch every shop pod; pages for "shop is gone" and "more than 5 % errors"; the network ways for it | Real errors arrive at the pager and are resolved later; a shop without pods pages too; tested with made-up series: the shop away for 10 seconds or a share of errors below 5 % wakes nobody; the walls of 9.3 still stand, and monitoring reaches only what it needs |
| 9.5-rebuild-from-git (B) | cap | The cluster is gone: rebuild everything from Git and last night's backup, through four broken joints; write a runbook | The backup's orders over HTTPS; the plan is empty, Git holds what was missing, and nothing was made by hand only; end to end: a commit goes live, and its errors page; walls, rights and secrets as before |

---

## 14. Milestones (build order)

Each milestone ends with a working, demoable state and passing CI. Don't start a milestone before the previous one's acceptance criteria pass.

### M0 — Repo bootstrap
- Multi-module Maven project (`devlab-core`, `devlab-app`, `devlab-cli`), Java version set, Spotless or similar formatter, `.gitattributes`, `.editorconfig`, licenses, README stub, CONTRIBUTING stub, `build.yml`.
- **Done when:** `mvn verify` passes locally and in CI; app starts and serves a "Hello devlab" page on `127.0.0.1:7777`.

### M1 — Core engine + Multipass
- Model classes, `LabRepository`, `LabValidator`, `MultipassProvider`, `SshKeyManager`, `RemoteExec`, `HostsFileSync`, `JobManager`, `ProgressStore`, `DoctorService`, `DefaultLabEngine` (start / check / reset).
- A temporary dev-only sample lab (`labs/00-sandbox/0.1-hello`) to exercise the engine. Removed in M3b when Module 1 shipped.
- Unit tests with a fake `VmProvider`; one manual integration test against real Multipass.
- Verify Multipass snapshot support on the current OS/driver; implement the delete+relaunch fallback.
- **Done when:** a JUnit/integration run can launch `devlab-lab1`, run setup, run check (FAIL), solve, check (PASS), reset.

### M2 — Web UI
- Security filters (token cookie, Host check, Origin check) first.
- Layout + course map + lesson page + hints + check results (HTMX fragments).
- SSE job log panel for start/reset.
- Terminal: WebSocket handler ↔ MINA PTY shell, xterm.js + fit addon, resize, reconnect, one tab per VM.
- Setup (doctor) page, VMs page, Settings page, en/uz UI strings.
- **Done when:** a new user can open the UI, pass Setup, start the sandbox lab, use the terminal, check, reset — without touching a command line on the host.

### M3 — Module 1 content + demo app
- `apps/shop` (with chaos endpoints, env config, actuator), `go-hello`, `py-hello`; release workflow for their artifacts.
- `vms/` definitions for `lab1`, `lab2`; base cloud-init; `vm-lib/check.sh`.
- Labs 1.1–1.9 with README (en; uz where ready), setup, check, hints, solution.
- `devlab lint` + shellcheck green.
- **Done when:** every Module 1 lab passes the `start → FAIL → solve → PASS` cycle locally.

### M4 — CLI + packaging → **v0.1 release**
- picocli client (`ui`, `doctor`, `list`, `start`, `check`, `reset`, `hint`, `vms`, `stop-all`, `lint`).
- jlink + jpackage per OS, `release.yml`, checksums.
- README with install steps per OS, screenshots, hardware requirements, SmartScreen/Gatekeeper notes.
- Manual test on Windows (Home or Pro), macOS (Apple Silicon), Ubuntu.
- **Done when:** a person who has never seen the project installs from the GitHub Release and completes lab 1.1 in under 15 minutes.

### M5 — Lab CI
- `labs-e2e.yml` running all labs in real VMs (GitHub-hosted with KVM, or self-hosted runner).
- **Done when:** nightly run is green and failures point to the exact lab + check line.

### After v0.1 — one module per release
- v0.2 Module 2 (milestone **M6**, `docs/plans/m6-module2.md`; done when every Module 2 lab passes the real-VM cycle locally and in labs-e2e, and v0.2.0 is released; **done**, v0.2.0 released 2026-12-10) · v0.3 Module 3 (milestone **M7**, `docs/plans/m7-module3.md`; done when every Module 3 lab passes the real-VM cycle locally and in labs-e2e, `apps-v0.3.0` and v0.3.0 are released; **done**, v0.3.0 released 2026-12-12: every lab passes in labs-e2e; locally only 3.4 and 3.8 ran, by hand with the packaged app on Windows, because downloads here were too slow for the rest; see the plan's step 8) · v0.4 Module 4 (milestone **M8**, `docs/plans/m8-module4.md`; done when every Module 4 lab passes the real-VM cycle locally and in labs-e2e, `apps-v0.4.0` and v0.4.0 are released; **done**, v0.4.0 released 2026-12-16) · v0.5 Module 5 (milestone **M9**, `docs/plans/m9-module5.md`; done when every Module 5 lab passes the real-VM cycle in labs-e2e, and locally as far as this machine's connection allows, and v0.5.0 is released; **done**, v0.5.0 released 2026-12-16) · v0.6 Module 7 (milestone **M10**, `docs/plans/m10-module7.md`; done when every Module 7 lab passes the real-VM cycle locally and in labs-e2e, `apps-v0.6.0` and v0.6.0 are released; **done**, v0.6.0 released 2026-12-17) · v0.7 Module 8 (milestone **M11**, `docs/plans/m11-module8.md`; done when every Module 8 lab passes the real-VM cycle locally and in labs-e2e, and v0.7.0 is released; **done**, v0.7.0 released 2026-12-23) · v0.8 Capstone (milestone **M12**, `docs/plans/m12-capstone.md`; done when 9.1–9.5 pass the real-VM cycle locally and in labs-e2e without any outside account, and v0.8.0 is prepared; it is tagged only after the owner's yes; **done**, v0.8.0 released 2026-12-27) · v0.9 Module 6, AWS & GCP (milestone **M13**, `docs/plans/m13-module6.md`; simulated locally and free; done when 6.1–6.8 pass the real-VM cycle locally and in labs-e2e without any account, every README says what differs from the real cloud, and v0.9.0 is prepared; it is tagged only after the owner's yes; planned 2026-12-27, for the owner's review) · v1.0 polish + code signing.
- Before each module: refine its lab table to the Module 1 level of detail (task + what check verifies) in this file.

---

## 15. Quality bar

- **Tests:** core logic unit-tested with a fake `VmProvider` and fake SSH. Parsers (`lab.yaml`, check output, multipass JSON) have table-driven tests with real sample outputs saved under `src/test/resources/`.
- **Errors:** every failure shown to the learner says what happened and what to do next. No stack traces in the UI (log them to `~/.devlab/logs/`).
- **Timeouts:** every external call (multipass, SSH, scripts) has a timeout.
- **Cross-platform:** use `Path`, never string-concatenated paths. Test path handling on Windows. No shelling out to host bash/PowerShell except to run the `multipass` binary.
- **Accessibility:** buttons have text labels, terminal has a visible focus state, colors pass 4.5:1 contrast for text on every background, in every theme and mode (`ThemeContrastTest`).
- **Performance:** course map renders < 200 ms; check results return within the lab's timeout; UI never blocks on a VM operation (always a job).
- **Dependencies:** keep the list short. Every new dependency needs a one-line reason in the PR description. Vendored JS files are pinned and listed with versions in `static/vendor/VERSIONS.md`.

---

## 16. Rules for Claude Code (copy into CLAUDE.md)

1. Work milestone by milestone (Section 14). Before coding, restate the milestone's "Done when" and list the files you'll create/change.
2. Keep PRs small: one feature per branch, tests included, CI green before merge.
3. Never add npm, Node, a frontend build step, Tailwind, React, or a database. Frontend = Thymeleaf + HTMX + Alpine + xterm.js, vendored.
4. Never run lab `setup.sh` / `check.sh` / `solve.sh` on the host. Only inside VMs over SSH.
5. Never bind the server to anything other than `127.0.0.1`. Never remove the token/Host/Origin checks.
6. All VM operations go through `VmProvider`; all remote commands through `RemoteExec`. No ad-hoc `ProcessBuilder` or SSH code elsewhere.
7. Lab content changes must pass `devlab lint` and shellcheck. Scripts use LF line endings and `#!/usr/bin/env bash`.
8. Prefer the standard Spring/Java way over clever code. Explain any non-obvious design choice in a short comment or the PR description.
9. When a decision isn't covered here, propose it, explain the trade-off in 2–3 lines, and wait for approval before building on it. Then update this file.
10. Keep this file up to date: when something is decided or changes, edit the relevant section in the same PR.

---

## 17. Open decisions

| Topic | Options | Default until decided |
|---|---|---|
| Project name | — | `devlab` |
| Lab languages | en only / en + uz | en required, uz optional per lab |
| Licenses | MIT + CC BY 4.0 / Apache-2.0 + CC BY 4.0 | MIT (code) + CC BY 4.0 (content) |
| Snapshots on Multipass HCS driver | supported / not | Decide in M1 after testing; fallback ready |
| Code signing | none / Windows + macOS signing | None until v1.0 |
| Tray icon / auto-update | — | Out of scope for v0.1 |

### Decided (2026-12-06)
| # | Topic | Decision | Why |
|---|---|---|---|
| D1 | Java version | **Java 25** from M0 | LTS; avoids a re-test before release. Dev machines can use a portable JDK in `~/.jdks`. |
| D2 | JSON/YAML | **Jackson 3** everywhere | Spring Boot 4 ships Jackson 3; one version, no duplicate libraries. |
| D3 | Lab content location | Read from a **directory**: repo `labs/`, `vms/`, `vm-lib/` in development (`devlab.content-dir`), `<app-image>/content/` when installed. No classpath loading. | One code path; `devlab lint` and contributors use the same folder. |
| D4 | Demo artifacts in VMs | `setup.sh` downloads a **pinned GitHub Release URL** (`apps-v*` release) with a SHA-256 check | Smaller installer, lab format unchanged; VMs need internet for apt anyway. |
| D5 | Scope moves | `devlab lint` is built in M1 (not M4). The real-VM cycle (`start → FAIL → solve → PASS`) is a `@Tag("vm")` JUnit harness (`LabCycleVmTest`), reused by `labs-e2e.yml`; there is no `solve` command in the shipped app. | CI needs lint before M4; keeps `solve.sh` out of the product. |
| D6 | M3 split | M3a (apps + VM base), M3b (labs) | M3 is the largest milestone. |
| D7 | GitHub | Private repo for now; made public before v0.1 | Owner decides when to publish. |
| D8 | Bind + formatting | `LoopbackOnlyCustomizer` forces 127.0.0.1 in code; Spotless + google-java-format in `verify` | Defense in depth for rule 5; zero-config formatting. |
| D9 | Snapshots on Windows | Verified: Multipass 1.17.0 with the **HCS** driver supports `snapshot`/`restore` (real-VM cycle passed 2026-12-06, ~5 min incl. image download). Delete + recreate stays as the fallback for drivers without snapshots. | Fast resets on the main target platform. |
| D10 | UI settings | `~/.devlab/config.yaml` (`profile`, `language`, `theme`, `mode`); the UI language comes from settings, not the browser. `theme` is a colour palette and `mode` is auto/light/dark (auto follows the computer). Settings also offers "delete all devlab VMs" (`LabEngine.deleteAllVms`) so a new profile can take effect. | One user, one machine; resizing VMs needs a recreate. |
| D11 | shop without services | `apps/shop` runs with **no external services by default**: `DB_URL` unset → in-memory H2, `REDIS_HOST` unset → in-process cache. Setting them switches to PostgreSQL / Redis without a rebuild. | Module 1 labs run only the jar on a 1–2 GB VM; later modules set the env vars. |
| D12 | shop Java level | `apps/shop` targets **Java 21** (`maven.compiler.release=21`), built with JDK 25. | Ubuntu 24.04 ships `openjdk-21-jre-headless`, so labs install Java from the Ubuntu archive with no extra download. |
| D13 | Lab state on Start | Each lab VM holds a marker of the lab it was last set up for. Start resumes (no setup) when every lab VM is on this lab; otherwise it restores the lab VMs to `clean` and runs setup. | Labs never start on a VM another lab changed, and Start never undoes a learner's fixes in break-fix labs. |
| D14 | Multi-VM labs | `setup`/`check` accept one script or a list on several VMs; `solution/solve-<vm>.sh` per VM. | Lab 1.8 checks from `lab2`; Module 2 sets up load balancer + web VMs. |
| D15 | CLI and the app process | The CLI talks to the app over `/api/**`; if no instance runs, it starts the app as a background process from its own Java runtime (no OS service) and waits for it. | One code path for UI and CLI; nothing to install system-wide. |
| D16 | Packaging shape | One jpackage app image with the jlinked runtime, both jars and `content/`; the `devlab` command is the CLI, and with no arguments it opens the UI. | One install, one command; the desktop shortcut and the terminal do the same thing. |
| D17 | Lab e2e CI runner | GitHub-hosted `ubuntu-24.04` with KVM; Multipass from snap; `labs-e2e.yml` nightly, by hand, and on lab-content PRs. Self-hosted only if hosted runners prove unreliable. | Free for a public repo, nothing to maintain; 4 vCPU / 16 GB fits Module 1. |
| D18 | Learn before practice | Each lab has a `TUTORIAL.md` (6.7): short steps in simple words, Run buttons that type a command into the lab terminal, and one-question quizzes. The lesson page shows Learn, then Practice. The open tab, step and whether Learn was read to the end are remembered per lab in the browser (`localStorage`), and the lesson panel width once for all labs; quiz answers are not saved. | Beginners need the commands explained before the task; doing them in the real terminal while reading keeps it hands-on. No server state, no new library. |
| D19 | Module 2 VM sizes | `lb`, `web1`, `web2`, `db` all follow the Settings profile (`standard` 2 GB / `lite` 1 GB); a lab uses at most 3 VMs (Start stops the others): worst case 3 GB on lite, 6 GB on standard. | Simplest, no new profile; fits an 8 GB host on lite. Revisit fixed 1 GB `lb`/`web2` only if the 8 GB Windows test shows memory pressure. |
| D20 | Lab 2.6 snapshots | Inside the VM: an LVM snapshot of a loop-backed volume, rolled back with `lvconvert --merge`. No learner touches Multipass; no new endpoint. Fallback: btrfs snapshots if a VM kernel lacks `dm-snapshot`. | A real server skill that a check can verify; devlab UI snapshot buttons would add endpoints and a security review and teach a click. |
| D21 | Packages for labs | Per-module cloud-init files pre-download the packages into the apt cache (part of the `clean` snapshot); setup and learners still run `apt install`, which is fast and doesn't depend on the archive. | Every Start/Reset restores `clean`, so installing at lab time would re-download Java/PostgreSQL each time (and twice per lab in CI); pre-installing would remove the "install" lessons. |
| D22 | Demo apps for Module 2 | Release `apps-v0.2.0`: `py-hello.tar.gz` (our source) and go-hello with an optional `HOST` env (listen on loopback); Flask + gunicorn from Ubuntu apt; pinned URLs + SHA-256 as in D4. | One source of truth; no PyPI inside VMs (venv is taught in Module 3). |
| D23 | labs-e2e for several modules | A matrix job per module, in parallel; PRs run only the modules they touch; disk cleanup before multi-VM jobs. | One job for all labs would come close to the 120-minute limit and the runner's disk; one job per lab repeats VM creation ~20 times. |
| D24 | Root login in 2.11 | For v0.2 root stays key-only (`PermitRootLogin prohibit-password`), because devlab runs setup/check as root; the README explains that a real server turns it off. Whether devlab moves to `learner` + `sudo` is decided when Module 8 is planned (decided: D64). | Changing devlab's execution path is a security-model change that belongs with the Security module. |
| D25 | v0.2 release testing | No macOS, Ubuntu or 8 GB Windows machine was available: v0.2's macOS and Linux packages are built and smoke-tested in CI only, as in v0.1, and the release notes say so. Windows: the packaged app ran Module 2 labs by hand (2.6, 2.10). | Releasing beats waiting for hardware; users on those systems are asked to report problems. Real-hardware runs come back when a machine is available. |
| D26 | Module 3 VM | One VM `docker`, fixed 2 CPU / 2 GB / 20 GB on both profiles. | The Compose stack and a Maven build don't fit in a 1 GB lite VM; 2 GB is still less than Module 2's 3-VM labs. A second Docker host only if a later module needs one. |
| D27 | Installing Docker Engine | From Docker's apt repo (key fingerprint checked, deb822 `Signed-By`), exact pinned versions (`DEVLAB_DOCKER_VERSION`, bumped by PR), installed by cloud-init so it is in `clean`; debs kept in the apt cache; `learner` in the `docker` group. 3.8 removes it and the learner installs it. | What Docker's own docs teach; labs start ready instead of paying an install at every Start/Reset. `docker` group is root-equivalent, but `learner` already has sudo. |
| D28 | Base images | The module's official images pinned by index digest in `vm-lib/docker.sh`, pulled once in cloud-init (part of `clean`): Docker Hub first, ECR Public (`public.ecr.aws/docker/library`) as fallback for the same digest, also when a download crawls (under 5 MiB in 60 s, seen with Docker Hub in the M7 step 2 spike); no credentials, no mirror of our own. Images that are not Docker Official Images have their own sources (Juice Shop: D67). The released `shop.jar` is also downloaded once in cloud-init, into `/var/cache/devlab/` (checked by SHA-256), so 3.2/3.4/3.7/3.8 don't fetch it at every Start/Reset. | Avoids Docker Hub's anonymous limit at every Start/Reset (and a 45 MB download per Reset that took up to 7 minutes on a slow link); mirroring on GHCR would mean devlab redistributes third-party binaries (§4). |
| D29 | `apps/django-blog` | Django 5.2 LTS, one model, SQLite in `DATA_DIR`, gunicorn, env-only settings, `/health`, hash-pinned requirements; source tarball in `apps-v0.3.0` with SHA-256. Container builds in Module 3 may use PyPI (extends D22). | Smallest app that teaches volumes and Python images; PostgreSQL is already covered by shop in 3.4. |
| D30 | Shop builds in Module 3 | 3.2/3.4/3.7/3.8 package the released `shop.jar` (`apps-v0.1.0`); only 3.5 builds `shop-src.tar.gz` with Maven in a build stage (Maven Central at build time); 3.6 uses django-blog. | One lab pays for a Maven build; each app gets one real build lesson; CI time stays reasonable. |
| D31 | How Module 3 checks prove Docker work | Read Docker's own state (`docker inspect`, `docker compose config --format json`, registry API); test the learner's image in the check's own throwaway container; base image by layer prefix; image files by `docker export`; a setup token proves "built from this source"; the caching check rebuilds a copy itself; one size method: the compressed "CONTENT SIZE" (`docker save \| wc -c`), fixed by the M7 step 2 spike. | Parsing Dockerfiles/compose files accepts things that don't work; probing only the learner's containers accepts ones started by hand. |
| D32 | Lab 3.8 "fresh server" | Setup purges the Docker packages (`apt-get purge`: after a plain `remove` the reinstall skips creating the `docker` group and `docker.socket` fails; M7 step 2) and removes the apt source, key and group; image data (`/var/lib/containerd`) and cached debs stay on disk. The learner installs Docker and fixes a broken compose project. | No extra VM and no Hub pulls at every attempt, while installing Docker the official way is still the lesson. |
| D33 | Module 3 in labs-e2e | The existing per-module matrix (D23), anonymous pulls, no Docker Hub login; the ECR fallback covers a 429. Split the job only if it passes 60 min. | Fork PRs can't read secrets, and a token inside a lab VM could leak through lab output. |
| D34 | Module 4 VM | One VM `k8s`, fixed 4 CPU / 4 GB / 25 GB on both profiles (not the 6 GB `big` size). 3 GB is tried in the M8 spike. | 6 GB can't run on an 8 GB computer; three nodes, shop and PostgreSQL need more than Module 3's 2 GB. |
| D35 | Cluster | k3d with one server and two agents; k3d, k3s (`stable` channel), kubectl and all images pinned by SHA-256 or digest, bumped by PR. | Two workers make drain, spreading and losing a node teachable; three VMs would cost three times the memory. |
| D36 | When the cluster is created | At VM creation, so it is part of `clean`; setup recreates it only when a lab has already used it. | Start and Reset stay fast, and the cluster has to survive a VM restart anyway (resume). |
| D37 | Images inside the cluster | A `registry:3` on the VM's loopback is the nodes' first mirror for `docker.io`; our apps are `registry.localhost:5000/<app>:<version>`. | Learners write normal image names without Docker Hub's limits; `k3d image import` copies every image to every node. |
| D38 | Demo app images | Built inside the VM from released artifacts; no GHCR image, no `shop-image.yml`. go-hello gets an optional `APP_VERSION` (`apps-v0.4.0`). | A published shop image would redistribute Java and Ubuntu, against §4. In Module 5 learners push to their own GHCR. |
| D39 | Gateway API in 4.7 | devlab switches on Traefik's Gateway provider; the learner writes one Ingress and one HTTPRoute. | Teaches the standard APIs, not k3s-specific Traefik setup. |
| D40 | How Module 4 checks prove it | API state (`kubectl get -o json`) plus behaviour from the check's own pods; k6 runs as a Job from its official image. | Grading YAML rejects valid styles and accepts things that don't work (as D31). |
| D41 | First boot on slow links | Launch and cloud-init limits 20 → 30 minutes (longer: D93), a log line before the wait, and `shop.jar` in `clean` for Module 2's VMs too. A download that stalls (under 1 kB/s for a minute) is tried again. When a first boot fails, the job's log ends with cloud-init's errors and the last lines of `/var/log/cloud-init-output.log`, since the next Reset deletes the VM. | The `k8s` VM downloads about 0.86 GB and creates a cluster; Resets stop downloading the jar. |
| D42 | Module 4 in labs-e2e | The existing per-module matrix, no registry login; split only above 60 min (as D33). | Nothing new to maintain. |
| D43 | Where Module 5's pipelines run | A local Gitea with Gitea Actions (GitHub's workflow syntax) in the VM, not the learner's GitHub account. *(D43–D50 were decided while the owner was away, with the order to go on; open for review.)* | No account or token needed, works offline, labs-e2e can test every lab; GitHub advises against own runners on public repositories. |
| D44 | Module 5 VM | One VM `ci`, fixed 4 CPU / 4 GB / 25 GB, with a one-node cluster to deploy to. | `ci` and `k8s` together would need 8 GB. |
| D45 | GitLab | Its own VM `gitlab` (4 CPU / 6 GB / 30 GB), used only by 5.6; no lab requires 5.6. | GitLab alone needs more memory than everything else in the module. |
| D46 | Where jobs run | Directly on the VM, as the user `gitea-runner` (label `ubuntu-latest`), not in containers; JavaScript actions use the VM's pinned Node.js. | Fast, and no 500 MB job image; the VM is throwaway, and 5.3 explains the risk. |
| D47 | App in the pipelines | `go-hello`, not shop. | Tests and builds in seconds without Maven Central. |
| D48 | How Module 5 checks prove it | The server's API plus the check's own commits, branches and pull requests, removed in a `trap`. What has to come back is kept on disk until it is back, so the next check repairs an interrupted one; one check at a time. | Grading the text of a workflow rejects valid solutions and accepts broken ones. |
| D49 | Module 5 tool versions | Pinned by SHA-256 or digest in `vm-lib/`, as D28 and D35. | Same content for every learner. |
| D50 | Module 5 in labs-e2e | The existing per-module matrix (D42). | Nothing new to maintain. |
| D51 | Web pages of lab servers with a login that everybody knows (Gitea, Jenkins, GitLab) | They only answer when asked for by an IP address, or by the VM's own name (`ci`, `gitlab`, `mon`, `sec`, `localhost`) from inside the VM; anything else gets 403. nginx in front of Gitea and Jenkins (`devlab_guard` in `vm-lib/guard.sh`), a setting in GitLab's own nginx. | Otherwise a website could reach them through DNS rebinding while the VM runs. Random passwords would have to be shown to the learner and would break the commands in the lessons. Accepted: a `ci` VM created by 0.5.0 is open after a Reset without internet (the log says so), and a website that guesses the address can read GitLab's public projects, because GitLab's API allows every origin. |
| D52 | Module 7 VM | One VM `mon`, fixed 4 CPU / 4 GB / 25 GB, for 7.2–7.7; 7.1 uses `k8s`. | A separate monitoring server is closer to real life, but two VMs don't fit next to a browser on an 8 GB computer. |
| D53 | How Module 7's tools run | As systemd services from binaries pinned by SHA-256, part of `clean`, with the smallest configuration that starts; the learner writes the part that the lab teaches. Grafana and Loki (AGPL-3.0) are downloaded from their makers, not redistributed. | Reading the host's journal and metrics from containers needs extra mounts that distract; writing the configuration is the lesson. |
| D54 | shop logs requests | `LOG_REQUESTS=true` (default off): one line per request with method, path, status, duration and a request id; the id is on every other line of that request too. shop also logs why it refuses an order, gives its durations buckets (p95), and counts injected errors under the path they hit. `apps-v0.6.0`; older labs keep their pinned jar. | nginx's access log has no id that connects a request with what the app did. |
| D55 | Traffic in Module 7 | A service `customers` of our own visits the shop and orders all the time. | Without traffic every graph is flat; a check has to know the true numbers. |
| D56 | How Module 7 checks prove it | As D48: by result. They query the tools' APIs, run the learner's own dashboard queries against what they measured, and cause small incidents that a `trap` takes back. | Grading the text of a configuration rejects valid solutions. Cost: 7.6 takes 1–2 minutes to check. |
| D57 | Web pages in Module 7 | Grafana, Prometheus and Alertmanager behind the guard of D51 (`vm-lib/guard.sh`); Loki, Alloy and the exporters on 127.0.0.1 only. | Prometheus and Alertmanager have no login at all. |
| D58 | Module 8 VMs | Module 2's `lb`, `web1`, `db` for 8.1, 8.2, 8.8; Module 5's `ci` for 8.5–8.7; one new VM `sec`, fixed 2 CPU / 2 GB / 20 GB, for 8.3 and 8.4 (Docker, Juice Shop, nginx with the guard, PostgreSQL, JDK and Maven). | Juice Shop on `docker` would download it at every Start of older VMs; on Module 2's lite VMs Juice Shop and a Maven build don't fit. |
| D59 | Juice Shop | The official image pinned by index digest, part of `clean`, run by its digest. Its container sits on an internal Docker network at the fixed address 10.250.250.2 (no route beyond it, no published port), behind the guard (D51) on port 3000. Two drops on its bridge, in INPUT and `DOCKER-USER` from a unit ordered before Docker, stop it from starting a connection to the VM or beyond. Every start of its service (also at boot and systemd's restarts) first checks that devlab's drops are the first rules of INPUT and `DOCKER-USER` and Docker's jump to `DOCKER-USER` the first of FORWARD (IPv4, and IPv6 where it is on), and refuses to start otherwise; `devlab_juice_start` also checks them with the network and the container's address once it answers, and stops it if one is wrong. Every reset takes out the rules others added about its bridge or subnet and puts devlab's first again. The container runs without capabilities, with `no-new-privileges`, 768 MB, 1.5 CPUs and 256 processes at most, in CTF mode with a random key per setup. Its guard also refuses reads, writes and WebSockets from other websites (owner, 2026-12-17): a request with an `Origin` that is not the address in the browser's bar (browsers send it with POST forms, cross-origin reads and WebSockets), or a cross-site one that isn't a navigation by `Sec-Fetch-Site`/`Sec-Fetch-Mode` (sent only over HTTPS today), gets 403; requests without these headers (curl, the checks), Juice Shop's own pages and a link to it pass. This breaks only Juice Shop's own CSRF challenge, which 8.3 doesn't use. Accepted (owner, 2026-12-17): other websites' plain GETs (images, links, no-cors) still reach Juice Shop, and one route without login (`/rest/products/:id/reviews`, MarsDB `$where`) runs code they send inside the container; the walls above keep it there. | The packaged Node.js release is x64 only; building from source downloads ~1 GB at every VM creation. |
| D60 | Module 8 tools | `nmap`, `fail2ban`, `wireguard-tools`, `age`, JDK, Maven from Ubuntu's archive; Trivy, gitleaks, SOPS from their GitHub releases pinned by SHA-256. Trivy: a version not named in GHSA-69fq-xp46-6x23 (March 2026 release attack), checksum and signature checked in the bump PR; never `trivy-action`, `setup-trivy` or the `aquasec/trivy` image. Their telemetry and version checks are off (§1: `TRIVY_DISABLE_TELEMETRY`, `TRIVY_SKIP_VERSION_CHECK`, `SOPS_DISABLE_VERSION_CHECK` for every user and the runner, written before any download; D61 adds `TRIVY_SKIP_DB_UPDATE` and `TRIVY_SKIP_JAVA_DB_UPDATE`). | Tools as Docker images mean more Docker Hub pulls, and exactly the path the attack used. |
| D61 | Trivy's database | Pinned by the SHA-256 of its layer (`db.tar.gz`), with each source's own manifest digest for it (ghcr.io, then mirror.gcr.io: `oras push` gives every registry its own manifest), downloaded once into `clean` (155 MB; 2.0 GB unpacked, shared read-only; only `trivy.db` and `metadata.json` are taken from it, as regular files, at most 8 GiB); every lab scan is offline, and `TRIVY_SKIP_DB_UPDATE` keeps a plain `trivy image` of the learner or the runner on it. Only if every source answers the pinned manifest with HTTP 404 or `MANIFEST_UNKNOWN` (any other failure takes nothing, and 8.5–8.7's Start tries the pinned build again), the newest build (tag `2`) of the same sources is taken, refused if its `org.opencontainers.image.created` is missing or older than the pinned build (no rollback), checked for its media type and single layer, logged loudly and stamped "unpinned" with its day; it stays frozen in `clean`, and the self-test then only asks that the planted image has findings. No Java database (Trivy would fetch 1.5 GB at the first jar; `TRIVY_SKIP_JAVA_DB_UPDATE` makes such a scan fail with Trivy's message instead): Module 8's scan labs use images without Java. Checks never count CVEs: they use a planted old base image and compare with their own scan on the same database. Bumped by PR at each module release. | The database of the day changes findings daily and turns the nightly run red at every new CVE. |
| D62 | Vulnerable shop | A small patch in 8.4's `files/`, applied to the pinned shop source and built inside `sec` only; `apps/shop` and its releases never contain it. It answers only inside `sec` (127.0.0.1). | A Maven profile or a second app puts vulnerable code into the real shop's source or adds an app to maintain. |
| D63 | Scope of every attack | Only lab VMs are targets. Attack tools exist only inside VMs (nmap; no brute-force tools, no sqlmap). The check's attacks go from one lab VM to another and are taken back in a `trap`. Every Module 8 README and tutorial says: attack only your own lab machines. Reviewed in every lab PR. | Blocking all outbound traffic from lab VMs breaks apt, the registry and the tutorials, and `sudo` can lift it. |
| D64 | D24 for Module 8 | Owner (2026-12-17): keep root login by key only for now; Module 8's READMEs and the audit boss name it as the one accepted exception and say why; re-open before v1.0. | Moving devlab to its own user changes `RemoteExec`, setup/check and every VM's base cloud-init for about the same security inside a throwaway VM. |
| D65 | Older `ci` VMs | Owner (2026-12-17): a `ci` VM made by 0.5/0.6 downloads the Module 8 tools (~0.3 GB, measured) at each Start and Reset of 8.5–8.7, and the log suggests deleting the VM once. Every bump of D61's database or of the tools makes existing `ci` VMs "older" in the same way, until they are deleted; accepted. A failure of these downloads in `ci`'s first boot doesn't fail it (Module 5 doesn't need them); it is logged, and 8.5–8.7's setups download what is missing and fail if they can't. | A VM `revision` that recreates old VMs is an engine change and deletes a VM without asking. |
| D66 | How Module 8 checks prove it | As D48/D56: by result. The check attacks from another lab VM and expects to fail, uses its own commits and pull requests, compares with random values setup made, restarts what it tests, and takes everything back in a `trap`. | Reading configuration text is fooled by files that aren't used. |
| D67 | Where Juice Shop comes from | Pulled by index digest from Docker Hub first, then from `mirror.gcr.io` (Google's public mirror of Docker Hub), also when Docker Hub crawls (as D28). A bump reads the new digest from Docker Hub, never from the mirror, and compares it with the image named in Juice Shop's GitHub release where it names one. The digest gives the integrity, wherever the bytes come from: containerd checks every manifest and layer against its digest while it pulls, and `devlab_docker_pull` checks at the end that the image's `.Id` is the pinned digest. Owner approved 2026-12-17. | Juice Shop is no Docker Official Image, so there is no ECR copy, and the project publishes it only on Docker Hub, whose blobs ran at 17 KB/s for an hour in the spike (mirror.gcr.io: 3.4 MB/s). Accepted: Google sees the pull, only when the fallback is used; a digest that nobody pulls may drop out of the mirror (then only Docker Hub is left: availability, not integrity). |
| D68 | Capstone: format | A small module of five labs: id 9, `labs/09-capstone`, 9.1–9.5; each setup builds the reference end of the lab before. No Java or UI change. *(D68–D80: decided on the owner's behalf 2026-12-23, for review; plan: `docs/plans/m12-capstone.md`.)* | One big lab gives no partial results and a mistake costs hours. Carrying state from lab to lab is closer to real life, but needs an engine change and lets a mistake in 9.1 spoil 9.4. |
| D69 | Capstone: VM | One new VM `cap`, fixed 4 CPU / 4 GB / 25 GB, built from `ci`'s helpers (its Git server keeps the name `ci`). *(On the owner's behalf 2026-12-23, for review.)* | Extending `ci` makes its first boot (~20 of 30 minutes) longer and older `ci` VMs slow (D65); `ci` + `k8s` + `mon` need 12 GB. Cost: one more VM to create, with about 2 GB of downloads (measured: 10 to 18 minutes). |
| D70 | OpenTofu or Terraform | OpenTofu (MPL-2.0); the lessons name both commands. *(On the owner's behalf 2026-12-23, for review.)* | Terraform's BUSL 1.1 would allow a learner's lab, but needs a licence judgement; OpenTofu is open source, has the same language, and can encrypt its state. Trade-off: Terraform is the better-known name. |
| D71 | OpenTofu: providers | Only `hashicorp/kubernetes` in OpenTofu's own build (D84 adds `aws` and `google`, on `cloud` only); it and the binary pinned by SHA-256 in `vm-lib/tofu.sh`, in a filesystem mirror inside `clean`, with no way to a provider registry (a registry *module* would still ask the internet: the labs use none); the lock file is committed (setup's copy has the checksums of both CPU types); no third-party modules. *(On the owner's behalf 2026-12-23, for review.)* | k3d/docker providers are community builds and would manage the cluster itself; helm is a second new tool; random/tls put passwords and keys into the state. |
| D72 | OpenTofu: state | In Gitea's Terraform state registry (`http` backend, locked), encrypted by OpenTofu. The login and the passphrase are only in `~/.config/infra.env` (mode 600, random per setup), which the learner's shell and the checks load. The spike showed that it works, and that in a public organization anybody who reaches Gitea can download the encrypted state, and that the known learner password opens more than the token does (9.1's README says both). *(On the owner's behalf 2026-12-23, for review.)* | A local file has no lock and no team; a state inside the cluster is lost with the cluster, which is 9.5's story. |
| D73 | Capstone: app | The real shop, built from source offline by the pipeline, with PostgreSQL in the cluster. *(On the owner's behalf 2026-12-23, for review.)* | Packaging the released jar is lighter, but a commit would change nothing and there would be nothing to test. go-hello has no database and no metrics. |
| D74 | Capstone: who may do what | The learner applies the platform (`acme/infra`); the pipeline delivers only the app (`acme/shop`) with a login for one namespace that can't change roles, quotas or NetworkPolicies. That namespace enforces pod security `baseline`, or the login could be root on the node through a privileged pod. Accepted, and said in the README: it reads the namespace's Secrets, can make itself a login without an end date (it may create Secrets), can fill the node's disk, can publish any route on port 80, also Traefik's `api@internal`, and can set the labels that policies allow, so it guards against mistakes, not attackers; the runner is as good as root on the VM (D46). *(On the owner's behalf 2026-12-23, for review.)* | `tofu apply` in the pipeline is closer to GitOps, but needs a cluster-admin login and the state's passphrase as CI secrets. |
| D75 | Capstone: image scan | Trivy with `--pkg-types os` on D61's database; the README says that the jar's libraries are not scanned. The base image is `eclipse-temurin:21-jre-jammy`, pinned by digest in `vm-lib/capstone.sh`: D28's noble pin has 5 HIGH findings with a fix in that database, jammy none (measured in the spike). *(On the owner's behalf 2026-12-23, for review.)* | Scanning the jar needs Trivy's Java database: 1.5 GB more in every first boot (D61). |
| D76 | Capstone: monitoring | Prometheus and Alertmanager as containers in the cluster, pinned by index digest, from Docker Hub, then `mirror.gcr.io` (as D67); the pager on the VM, only on the gateway of the cluster's network (`172.28.0.1`, set by `DEVLAB_K8S_GATEWAY` on `cap` only) and only for that network; `promtool` and `amtool` copied from the images onto the VM; no Grafana, no Loki, no web page. *(On the owner's behalf 2026-12-23, for review.)* | Services on the VM (as in Module 7) can't reach pods and would leave no network rule to write; Grafana and Loki cost ~0.5 GB of memory and are taught in Module 7. |
| D77 | Capstone: network | Default-deny NetworkPolicies (k3s enforces them) and HTTPS with a small CA of the lab's own, made by the learner in `~/ca`; no ufw. The CA's key is never in Git, and the CA is never installed on the learner's computer. *(On the owner's behalf 2026-12-23, for review.)* | Docker's published ports bypass ufw, and a default deny can cut off the registry or devlab; Modules 2 and 8 teach ufw. cert-manager is one more tool and three images. |
| D78 | How Capstone checks prove it | As D48/D56/D66, by result. `hello-repo.sh`'s push-and-take-back code gets settings (repository, namespaces, image or whole pod template to put back; defaults as today) instead of a copy; the learner's OpenTofu code runs in checks as `learner`, never as root. *(On the owner's behalf 2026-12-23, for review.)* | Two copies of delicate clean-up code drift apart. Cost: Modules 5 and 8 are run again for that change. |
| D79 | Order, CI, release | v0.8 Capstone, v0.9 Module 6 (simulated, free), v1.0 polish + signing. One CI job, split above 60 minutes (D42). v0.8.0 is prepared, tagged only after the owner's yes. *(On the owner's behalf 2026-12-23, for review; the order and Module 6 free: owner.)* | Module 6 can reuse the Capstone's OpenTofu parts; releases stay the owner's decision. |
| D80 | Capstone: time limits | A check is one web request, so a solved lab's check takes at most 5 minutes (as 4.6's today; 9.2 needed up to 5 min 21 s on a computer under load) and its waits add up to less than 8; the plan has a budget per step, and the spike measured both numbers in browsers. To fit, 9.2 doesn't test a failing test again (5.7 does). No Java change: the spike's first boots took 10 to 18 minutes, and answers after 5 and 8 minutes arrived in Chrome, Edge and with the CLI's client (Firefox and devlab's own server not tested). *(On the owner's behalf 2026-12-23, for review.)* | Checks as Jobs would lift the limit, but change engine, page and CLI; the spike measured what browsers accept. |
| D81 | Module 6: AWS emulator | Floci 2.8.0 (MIT; never older than 2.7.0, because of its advisories) as a container pinned by index digest, from Docker Hub, then `mirror.gcr.io`; the spike (M13 step 2) confirmed it, so plan B, MiniStack, isn't needed. *(D81–D92: decided on the owner's behalf 2026-12-27, for review; plan: `docs/plans/m13-module6.md`.)* | Measured: its machines run, its security groups filter (with limits, D86) and its rights are refused; of the free ones that promise this, it is the most used. AWS's own emulator says it isn't for testing rights; Moto runs nothing; LocalStack needs an account. Trade-off: a young, fast project with 38 advisories so far, 9 of them critical, one a way around the enforcement of rights. |
| D82 | Module 6: Google Cloud | One lab (Cloud Storage, a service account, Cloud Run) with floci-gcp 0.17.0. No machines, no AI service. *(On the owner's behalf 2026-12-27, for review.)* | It has no instance groups, no load-balancer traffic and no firewall; Google's own emulators have no storage, machines or IAM. More labs would teach what isn't there. |
| D83 | Module 6: VM | One new VM `cloud`, fixed 2 CPU / 3 GB / 20 GB (measured: at least 1.8 GB of memory free). *(On the owner's behalf 2026-12-27, for review.)* | `docker` has 2 GB, and its older VMs would download 0.7 GB at every Start (D65); `cap` is full. Cost: one more VM, 1.0 GB of downloads. |
| D84 | Module 6: tools | AWS CLI v2 from AWS's versioned address (PGP signature checked in the bump PR, SHA-256 pinned); OpenTofu (D70) with the providers `aws` and `google` in D71's offline mirror, on `cloud` only and unpacked there (815 and 141 MB), so that `tofu init` only links to them (28 KB per folder instead of 778 MB for `aws`); both the zip and its unpacked files are pinned by SHA-256, and the providers' signatures checked in the bump PR; no `gcloud`. *(On the owner's behalf 2026-12-27, for review.)* | The tools people use at work. `gcloud` is big and wants a login. |
| D85 | Module 6: machine image | One image of our own, `ami-devlab`, built in `clean` from D28's Java image with go-hello, shop, and what Floci would otherwise install in each machine (`openssh-server`, `socat`, `curl`); Floci's catalog names only this one, also as the default for an id it doesn't know, which would be a download otherwise. It runs `/etc/rc.local` at every start (user data runs only once, and there is no systemd) and stops at once (`STOPSIGNAL SIGKILL`). Two helper images are prepared in `clean` too: socat pinned, the packet filter's built from a pinned Alpine; disks are only written down (`FLOCI_SERVICES_EC2_VOLUME_BLOCK_DEVICES=false`), because real ones need a download. *(On the owner's behalf 2026-12-27, for review.)* | With stock images each machine would run `apt install` at its start: slow, and not offline. |
| D86 | Module 6: honesty | Three words in every README and check: **works** (tried by the check), **written down** (stored without effect; a line that reads it says "as written"), **not here** (reading only). Floci's enforcement of rights, S3 rules and signatures is on, its packet filter only in 6.2 and 6.3 (in 6.5 and 6.8 the security groups are "as written", because the filter shuts the balancer out). With the filter on, machines answer only at their public address (`FLOCI_SERVICES_EC2_CONTAINER_IPS_ROUTABLE=true`), a rule for one machine must name its private one. After a restart of the VM the machines come back at their addresses, because Floci is killed before Docker stops (a polite end writes them down as stopped); the checks look first. Checks don't use the learner's `~/.aws/cli/cache`: it keeps a role's session after the rule has changed. In 6.7 three gaps of floci-gcp are named in the README and no line rests on them: outside buckets a request without a token may do everything, anybody can get a token for a service account, and `public_access_prevention` isn't enforced. Inside a machine only the keys from the metadata address count: a machine without a role gets the all-powerful `test` keys in its environment. A check first proves with a user of its own that the emulator refuses, and that a key belongs to exactly the expected user or role (the key `test` may do everything), or the line fails. *(On the owner's behalf 2026-12-27, for review.)* | By default Floci allows everything, and it allows actions it doesn't know, so wrong rights would pass unseen. |
| D87 | Module 6: left out | Budget alerts, scaling by load, Multi-AZ, NAT gateways, AI services, managed Kubernetes, functions; the first four are explained in the tutorials. *(On the owner's behalf 2026-12-27, for review.)* | The emulator stores them without effect; a check could only read back what was typed in. |
| D88 | Module 6: place in the course | Between Modules 5 and 7. 6.1–6.4 use only `aws`; 6.5's tutorial has OpenTofu in two cards, and state, locks, imports and drift stay in 9.1. *(On the owner's behalf 2026-12-27, for review.)* | Learners who go in order haven't seen 9.1 yet. After the Capstone, a boss would come before the lessons. |
| D89 | Module 6: the real cloud | Only as optional text at the end of a tutorial, without Run buttons, never checked; the READMEs say never to type a real key into the VM. *(On the owner's behalf 2026-12-27, for review; "at most optional": owner.)* | A clean-up that fails would cost the learner money. |
| D90 | How Module 6 checks prove it | As D48/D56/D66/D78, by result: requests from inside machines and with the learner's own keys, a machine started from their template, one taken away and waited for; all of the check's things are tagged and taken back; 5 minutes at most when solved (D80). Root never runs `aws` on the learner's files (they can name programs to run): the values are read as `learner`, checked, and passed in a clean environment. Every call names the emulator's address. Keys, seeds and passwords never stand on a command line, in the journal or in a FAIL line. *(On the owner's behalf 2026-12-27, for review.)* | A configuration can look right and not work. |
| D91 | Module 6: where the emulator listens | Only on 127.0.0.1 inside the VM: its API, the balancers' ports, and everything it publishes (SSH 2200–2299, machines 30000–30999; `FLOCI_DOCKER_PUBLISHED_PORT_BIND_ADDRESS=127.0.0.1`). Web console off, no link in the lesson, so no guard (D51). Only the services that the labs use are on, in both emulators; floci-gcp's Compute Engine stays in its mock mode, because the provider asks it. A drop rule in `DOCKER-USER` for new connections from any interface but Docker's own (as D59), without which Docker doesn't start, and `cloud.sh` stops, and removes the emulators, if anything but SSH listens outside loopback. No lab runs foreign or attacked code in a machine: it is root of the account. A resolver in the VM answers `*.localhost.floci.io`, `googleapis.com`, `pkg.dev` (Google's images) and `amazonaws.com` with 127.0.0.1 (IPv4) and nothing (every other type), so that no request reaches a real cloud; it stays on during repairs, and only the AWS CLI's download goes past it, by one name. It has the VM's Docker socket. Pinned; bumped before each release. *(On the owner's behalf 2026-12-27, for review.)* | Whoever controls the socket is root on the VM; `learner` has `sudo` there anyway, and nobody else can reach it. The console had an advisory in December 2026. |
| D92 | Module 6: CI and release | One job (D42, estimate 36–51 minutes). v0.9.0 is prepared, tagged only after the owner's yes. *(On the owner's behalf 2026-12-27, for review.)* | Nothing new to maintain; releases stay the owner's decision. |
| D93 | First boot on very slow links | Multipass stops waiting after 29 minutes (D41: devlab's own limit is 30). If the VM is still installing then, devlab goes on: it asks the VM every 15 seconds, for about 90 more minutes, and shows the downloads; then cloud-init's own result counts (30 minutes at most, as before). Before, the job failed, and the next Start deleted the VM and downloaded everything again. Short questions and not one long command, so a connection that breaks or a computer that sleeps doesn't matter. Found while trying v0.8.0 by hand: `cap` (1.8 GB) needed 32 minutes, with parts at 0.25 MB/s. *(On the owner's behalf 2026-12-27, for review.)* | Raising Multipass's own limit would wait in silence. Not covered: Ubuntu's image itself takes longer than 30 minutes, or devlab is closed meanwhile; then the next Start begins again. |
