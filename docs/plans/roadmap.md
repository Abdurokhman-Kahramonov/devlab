# Plan: Roadmap to v0.1 (M0–M5)

Status: **approved 2026-12-06** — decisions D1–D10 taken as recommended (recorded in project.md §17 "Decided").
Each milestone gets its own detailed plan
(`docs/plans/mN-<name>.md`, with class signatures and test lists) when it starts. This file fixes
the order, the scope and the PR breakdown.

What came after v0.1 (M6 to M13) is in project.md §14, with one plan per milestone in this folder. The newest is
[M13, Module 6 (AWS & GCP, simulated and free)](m13-module6.md) → v0.9; after it only v1.0 (polish, code signing) is left.

## Goal
Reach the v0.1 release: a person installs devlab from a GitHub Release and finishes lab 1.1 in under
15 minutes on Windows, macOS or Linux. The way there is milestones M0–M4, then M5 (lab CI). Each
milestone ends demoable, with CI green.

## How every step is done
One numbered step below = one branch = one PR.

1. `architect`: detailed milestone plan, then the human approves it.
2. `senior-developer` (code) or `lab-author` (labs/vms).
3. `tester`: runs the plan's tests and the "Done when".
4. `code-reviewer` reviews every PR. `security-reviewer` reviews any PR touching the server, token,
   WebSocket, SSH, processes, paths or CI.
5. Merge.

Until a GitHub remote exists, branches are local and "CI green" means `mvnw -B verify` locally.

## Environment found on the main dev machine (Windows 11 Pro)
- JDK 17 is the default `JAVA_HOME`. JDK 21 is installed at `C:\Program Files\Java\jdk-21`; JDK 22 and
  23 (Corretto) are also installed. **No JDK 25.**
- Maven 3.9.9. The wrapper pins Maven 3.10.2.
- Spring Boot latest is **4.2.0**. Boot 4 brings **Jackson 3** (`tools.jackson.*`) and new, modular
  test packages.
- **Multipass is not installed.** It is needed from M1 onward.
- No GitHub remote yet. Old Spring Initializr scaffold (`src/`, `HELP.md`) is still on disk and must be
  deleted in M0.

---

## M0 — Repo bootstrap
**Done when:** `mvn verify` passes locally and in CI, and the app serves a "Hello devlab" page on
`127.0.0.1:7777`.

| Step | PR | Contents |
|---|---|---|
| 0.1 | Build skeleton | Parent POM (`dev.devlab:devlab-parent:0.1.0-SNAPSHOT`, parent `spring-boot-starter-parent` 4.2.0); modules `devlab-core` (plain jar, no Spring), `devlab-app` (Boot), `devlab-cli` (picocli 4.7.7); Spotless + google-java-format bound to `verify`; Maven Wrapper; delete old scaffold |
| 0.2 | Hello page | `DevlabApplication`, `PageController` `GET /`, Thymeleaf `index.html`, `application.yaml` (`127.0.0.1:7777`), `LoopbackOnlyCustomizer` (forces the bind address to `127.0.0.1` whatever the config says), CLI `--version` stub |
| 0.3 | Repo files | `.gitattributes` (spec LF rules + `mvnw`/`*.cmd`), `.editorconfig`, `LICENSE` (MIT, "devlab contributors"), `LICENSE-CONTENT` (CC BY 4.0 official text), README stub, CONTRIBUTING stub, `CLAUDE.md` (Section 16 + local env notes), `.claude/agents/*` |
| 0.4 | CI | `.github/workflows/build.yml`: `permissions: contents: read`. It runs `./mvnw -B verify`, a CRLF check on `*.sh/*.yaml/*.yml/*.md`, and shellcheck on tracked `*.sh` (passes when there are none). Actions are pinned by SHA (checkout v7.0.1, setup-java v6.3.0 Temurin) and Maven is cached |

**Tests:**
- Context loads.
- `GET http://127.0.0.1:<random port>/` returns 200 and contains "Hello devlab".
- A unit test shows `LoopbackOnlyCustomizer` sets `127.0.0.1` even with `server.address=0.0.0.0`.
- The CLI `--version` exits with 0.

**Risks:**
- Boot 4 moved some test classes (`@LocalServerPort`, `@WebMvcTest`). Use `${local.server.port}` and
  `java.net.http.HttpClient` to stay version-proof.
- google-java-format must match the JDK in use.

---

## M1 — Core engine + Multipass (all in `devlab-core`, no Spring)
**Done when:** a JUnit/integration run can launch `devlab-lab1`, run setup, run check (FAIL), solve,
check (PASS), and reset.

**Prerequisite:** Multipass 1.17+ (HCS driver) installed on this machine.

| Step | PR | Contents |
|---|---|---|
| 1.1 | Model + data dir | Records: `Lab`, `LabSummary`, `Course`, `Module`, `VmSpec`, `VmStatus`, `CheckReport`, `CheckItem`, `Job`, `Progress`. `DevlabHome`: all `~/.devlab` paths via `Path`, overridable for tests. Strict validators for lab IDs and VM names, used everywhere input enters |
| 1.2 | Lab loading + lint | `LabRepository` (reads `labs/` from a directory; see D3). YAML parsing with Jackson YAML, no polymorphic typing, unknown fields rejected. `LabValidator` (all 6.2 rules: CRLF, shebang, referenced files, VMs exist, path traversal). **`devlab lint` CLI command moved here from M4**, because CI lab lint needs it before M4 and it runs without the app |
| 1.3 | Multipass provider | `VmProvider` + `MultipassProvider`. Binary discovery (PATH + per-OS locations). Internal `ProcessRunner`: arg lists only, timeout, streams to `LogSink`, used **only** inside `vm/`. JSON parsing of `list`/`info`/`version`. Error mapping ("Multipass is not running…"). Fixtures: real outputs captured on Windows (and Linux later) in `src/test/resources/multipass/` |
| 1.4 | SSH | `SshKeyManager` (ed25519, OpenSSH format, owner-only permissions: POSIX perms or Windows ACL). `SshClientService` (one MINA client, known_hosts per VM, replaced on relaunch). `RemoteExec`: exec with timeout + streaming + exit code, file upload via SFTP. `ShellSession` (PTY, resize, user `learner`) |
| 1.5 | VM definitions | `vms/profiles.yaml`, `vms/lab1.yaml`, minimal `base-cloud-init.yaml`, minimal `vm-lib/check.sh`. `CloudInitRenderer`: merges files in order, injects the public key, embeds `vm-lib`, writes to `~/.devlab/cloud-init/` |
| 1.6 | Jobs + progress | `JobManager`: bounded executor; one VM-mutating job at a time, a second gets `JobBusyException` (becomes 409 later); ring buffer + `logs/<jobId>.log`. `ProgressStore`: atomic temp+rename write; a corrupt file is moved aside with a warning, never crashes |
| 1.7 | Engine | `HostsFileSync`, `CheckOutputParser` (PASS/FAIL/INFO, CRLF, junk lines, empty output). `DefaultLabEngine`: start (stop other VMs → launch/start → snapshot `clean` → hosts → setup), check, reset (restore snapshot **or** delete+relaunch fallback), stopAll. All tested with `FakeVmProvider` + `FakeRemoteExec` (missing/stopped VM, launch fails, timeout, non-zero exit, busy) |
| 1.8 | Doctor | `DoctorService`: Multipass version/driver/daemon, RAM, cores, free disk, SSH key. Each check has a fix message and per-OS install hints |
| 1.9 | Sandbox lab + real-VM test | `labs/00-sandbox/0.1-hello` (setup/check/solve). `LabCycleIT` (`@Tag("vm")`, excluded from the default build) runs start → check FAIL → solve → check PASS → reset → check FAIL. **Snapshot support on the HCS driver is tested here and the result recorded in project.md §17** |

**Risks:**
- HCS snapshot support is unknown. The fallback is built in 1.7 regardless.
- Ed25519 in MINA may need `net.i2p.crypto:eddsa` or BouncyCastle depending on the JDK. Check in 1.4
  and keep it to one dependency.
- Windows ACL handling for the private key.
- Multipass JSON format differences between versions.

---

## M2 — Web UI
**Done when:** a new user can open the UI, pass Setup, start the sandbox lab, use the terminal, check
and reset, without touching a command line on the host.

| Step | PR | Contents |
|---|---|---|
| 2.1 | Security first | Random 32-byte token. `session.json` (owner-only). `?token=` → `HttpOnly; SameSite=Strict` cookie → redirect that strips the token. Cookie filter (all but static), Host allowlist filter, Origin check on POST + WS handshake. Port 7777, else the next free port. Tests from the tester's security checklist. **security-reviewer gate** |
| 2.2 | Shell of the UI | Layout. Vendored HTMX 2, Alpine 3, xterm.js + fit addon, recorded in `static/vendor/VERSIONS.md` with SHA-256. `app.css` (light/dark, contrast). `messages.properties` / `messages_uz.properties` with English fallback. Global error handling: friendly page, no stack traces, details to `~/.devlab/logs/` |
| 2.3 | Course map + lesson | `/` course map with progress. `/labs/{id}` README rendered by commonmark + GFM tables with **raw HTML disabled**. Hints revealed one by one. Check results fragment |
| 2.4 | Jobs in the UI | Start/Reset/Stop-all POSTs return the log panel fragment. 409 shows the running job. SSE `/jobs/{id}/events` (`log`/`status`/`done`). Buttons disabled while a job runs |
| 2.5 | Terminal | `TerminalWebSocketHandler` ↔ `ShellSession`. Handshake checks cookie + Origin + VM name. Resize control message. Close semantics both ways. One tab per lab VM. Reconnect button |
| 2.6 | Setup, VMs, Settings, startup | `/setup`, with an automatic redirect when doctor finds blocking failures. `/vms`. `/settings` (`config.yaml`: profile, language, delete all VMs). Browser opens on startup. A second launch just opens the browser at the running instance |

**Risks:**
- WebSocket backpressure with fast terminal output.
- `Desktop.browse` is unavailable on some Linux setups, so the fallback prints the URL.
- HTMX + SSE reconnect behaviour.

---

## M3 — Module 1 content + demo apps (proposed split, see D6)
**Done when:** every Module 1 lab passes the start → FAIL → solve → PASS cycle locally.

**M3a: apps + VM base**

| Step | PR | Contents |
|---|---|---|
| 3.1 | `apps/shop` | Boot 4, Web, JPA, PostgreSQL, Redis cache, Actuator (liveness/readiness), Prometheus, structured JSON logs, env-only config, chaos endpoints behind `CHAOS_ENABLED`. Own `pom.xml`. Tests use Testcontainers if Docker is available, otherwise H2 for unit tests |
| 3.2 | `apps/go-hello`, `apps/py-hello` | `/` + `/health`; port taken from env |
| 3.3 | Apps release | `apps-release.yml` builds `shop.jar` and go-hello amd64/arm64 binaries on tag `apps-v*`; SHA256SUMS |
| 3.4 | Final VM base | Full `base-cloud-init.yaml` (§7.3), `vms/lab2.yaml`, final `vm-lib/check.sh`. `LabCycleIT` is parameterized over **all** labs, and the same harness is reused by M5 |

**M3b: labs.** Each step is one PR, each through lab-author → tester (real VM cycle) → code-reviewer:
- 3.5: 1.1
- 3.6: 1.2
- 3.7: 1.3
- 3.8: 1.4
- 3.9: 1.5
- 3.10: 1.6
- 3.11: 1.7 (B)
- 3.12: 1.8
- 3.13: 1.9

Labs 1.6 and 1.7 need `shop.jar` inside the VM (see D4). Their VMs install Java from Ubuntu apt.

**Risks:**
- The reboot check in 1.6 needs the engine to tolerate an SSH drop and reconnect.
- The tcpdump pcap check in 1.9 must not be flaky.
- Low-RAM hosts running two VMs (lite profile).

---

## M4 — CLI + packaging → **v0.1**
**Done when:** a person who has never seen the project installs from the GitHub Release and completes
lab 1.1 in under 15 minutes.

| Step | PR | Contents |
|---|---|---|
| 4.1 | JSON API | `/api/course`, `/api/labs/{id}`, `/api/jobs/{id}`, plus POST start/reset/check, all behind the same token/Host/Origin rules |
| 4.2 | CLI | HTTP client that reads `session.json` and starts the app headless if it isn't running. Commands: `ui`, `doctor`, `list`, `start`, `check`, `reset`, `hint`, `vms`, `stop-all` (`lint` already exists from 1.2) |
| 4.3 | Packaging | jdeps → jlink runtime. One jpackage app-image with **two launchers**: the GUI app, and the `devlab` console launcher (`--add-launcher`, `--win-console` on Windows). Content dirs `labs/`, `vms/`, `vm-lib/` (+ `shop.jar` if D4=b) ship inside the image. Outputs: `.msi`, `.dmg` (arm64 + x64), `.deb`, and portable zip/tar.gz. Adding to PATH: WiX override on Windows, symlink in the deb postinst, documented manual step on macOS |
| 4.4 | `release.yml` | Matrix of Windows, macOS arm64, macOS x64 and Ubuntu. WiX installed and verified on Windows. SHA256SUMS, release notes. **Switch to Java 25 here if D1 = "21 now, 25 later"** |
| 4.5 | Docs + manual test | README install steps per OS, hardware requirements, SmartScreen/Gatekeeper notes, screenshots. Manual run-through on Windows, macOS (Apple Silicon) and Ubuntu. **Security review of the release**, then tag `v0.1.0` |

**Risks:**
- jpackage PATH handling differs per OS.
- The macOS x64 runner may not be available.
- The unsigned installers' first-run experience (SmartScreen/Gatekeeper).

---

## M5 — Lab CI
**Done when:** the nightly run is green, and failures point to the exact lab and check line.

| Step | PR | Contents |
|---|---|---|
| 5.1 | Runner spike | Check (with a web search + a test run) that GitHub-hosted Ubuntu runners with KVM can run Multipass. If not, write a self-hosted runner proposal with trade-offs. Record the decision in §17 |
| 5.2 | `labs-e2e.yml` | Nightly + manual; runs `LabCycleIT` (from 3.4) per lab as a matrix; the failure output quotes the lab ID and the `FAIL` line; logs uploaded as artifacts |

---

## Decisions (all taken as recommended on 2026-12-06; see project.md §17)

| # | Topic | Options | My recommendation |
|---|---|---|---|
| D1 | Java version | (a) install JDK 25 now and build on 25 from M0; (b) build on 21 now, switch before M4 | **(a)** if you can install JDK 25 now: switching later means re-testing everything. Otherwise (b) |
| D2 | Jackson version | Jackson 3 (Boot 4 default) everywhere, `devlab-core` included / Jackson 2 in core | **Jackson 3 everywhere**: one version, no duplicate libraries |
| D3 | Where labs are read from at runtime | (a) a directory: the repo `labs/` in dev, `<app-image>/labs/` when installed; (b) from the classpath in the app jar | **(a)**: one code path; `devlab lint` and contributors use the same folder. Drop classpath loading from §5 |
| D4 | How `shop.jar` gets into lab VMs | (a) `setup.sh` downloads a pinned GitHub Release URL (needs a public repo + an `apps-v*` release before M3 is done; needs internet in the VM); (b) shipped inside the installer, and the engine uploads it to `/opt/devlab/artifacts/` over SFTP (adds an `artifacts:` field to `lab.yaml`, about +25 MB to the installer) | **(a)** for simplicity and a smaller installer; VMs need internet for apt anyway. (b) changes the lab format, so it needs your call |
| D5 | Scope moves | `devlab lint` moves from M4 to M1; the real-VM cycle harness (`LabCycleIT`) is built in M1/M3 and reused by M5, instead of a hidden `solve` command in the product | **Yes**: keeps `solve.sh` out of the shipped app |
| D6 | Split M3 | M3a (apps + VM base) and M3b (labs) | **Yes**: M3 is the largest milestone |
| D7 | GitHub repo | Create it now (M0 "CI green" needs it) / later | Create it now. I need the owner/org name (it is also used for GHCR) |
| D8 | Already noted in project.md, please confirm | `LoopbackOnlyCustomizer` enforces 127.0.0.1 in code; formatter = Spotless + google-java-format | Keep both |
| D9 | Multipass on this machine | Install before M1 (1.17+, HCS driver) | Needed for M1 step 1.3 fixtures and 1.9 |
| D10 | Old scaffold | Delete `src/`, `HELP.md`, and replace the root `pom.xml` in M0 | My delete was blocked by the permission check. Delete it yourself, or allow me to |
