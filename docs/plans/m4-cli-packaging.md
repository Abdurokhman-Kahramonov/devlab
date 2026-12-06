# Plan: M4 — CLI + packaging → v0.1 release

Status: **releasing** (started 2026-12-07). Steps 1–3 done (#7, #8, #9); step 4: README, screenshots
(#11), security and code review done, Windows install tested by hand; `v0.1.0` is tagged after M5's
cloud-init fix (#10) merges, since Linux users can't create VMs without it. The "Done when" test
(someone new installs and finishes lab 1.1 in 15 minutes) needs a real first-time user.

## Goal
Done when (project.md §14): a person who has never seen the project installs from the GitHub
Release and completes lab 1.1 in under 15 minutes.

## What exists
- `devlab-cli` has only `lint`. The app has HTML endpoints and `POST /api/login-code`; `/api/**`
  accepts only the master token (Bearer, from `session.json`). `RunningInstance` (app) finds a
  running instance from `session.json` + a port probe.
- No JSON API, no packaging, no `release.yml`.

## Steps (PRs)

### 1. JSON API (`devlab-app`, package `web.api`)
| Method | Path | Returns |
|---|---|---|
| GET | `/api/course` | modules → labs (id, title, status) |
| GET | `/api/labs/{id}` | lab detail (title, vms, hint count, links, status) |
| POST | `/api/labs/{id}/start` \| `/reset` | `{jobId}` (202) |
| POST | `/api/labs/{id}/check` | check report (items, passed, exit code) |
| GET | `/api/labs/{id}/hints/{n}` | hint markdown (text/markdown) |
| GET | `/api/jobs/{id}?from=N` | status + log lines from N (CLI polls; no SSE client needed) |
| GET | `/api/vms` | VM list |
| POST | `/api/vms/stop-all` | `{jobId}` |
| GET | `/api/doctor` | doctor results |
Errors are RFC 9457 `ProblemDetail` without stack traces. Same services as the HTML controllers, so
no logic is duplicated. Tests: MockMvc-style over the real server like `SecurityTest` (Bearer
required, cookie refused already covered).

### 2. CLI client (`devlab-cli`)
- `RunningInstance` (instance discovery) moves from `devlab-app` to `devlab-core` so both use it.
- `ApiClient`: `java.net.http`, `NO_PROXY`, connect 1 s / request 30 s (check: lab timeout + 30 s),
  Jackson 3. No new dependency.
- Commands: `ui`, `doctor`, `list`, `start`, `check`, `reset`, `hint <id> [n]`, `vms`, `stop-all`,
  `quit` (added: a background app has no window to close; `POST /api/quit`), `lint`. Lab ids accept the short form (`1.4` → `1.4-processes`) when unique.
- Start/reset/stop-all print the job log as it grows (poll `/api/jobs/{id}?from=` every 500 ms).
- Exit codes: 0 ok/PASS, 1 check FAIL, 2 usage, 3 app not reachable or job failed.
- **Auto-start (D15):** if no instance runs, the CLI starts the app as a separate process: `java`
  of its own runtime (`java.home`) with the app jar from the app folder (`-Ddevlab.app-dir=$APPDIR`
  set by the launcher), `--devlab.open-browser=false`, output to `~/.devlab/logs/app.log`; waits
  up to 60 s for `session.json` + `/api/course`. `devlab ui` does the same with the browser on.
  In development (no app dir) it prints how to run the app instead.

### 3. Packaging (`packaging/`, `release.yml`)
- **One app image, one command (D16):** jpackage app image `devlab` with the jlinked runtime,
  `devlab-app.jar` (Spring Boot fat jar), `devlab-cli.jar`, and `content/` (`labs/`, `vms/`,
  `vm-lib/`, D3). Launcher `devlab` = the CLI; with no arguments it runs `ui`. The desktop/Start
  menu shortcut runs `devlab` (Windows: an extra GUI launcher without a console window).
- jlink module list fixed in `packaging/modules.txt` (from `jdeps` on both jars, checked in CI by
  starting the packaged app and calling `/api/course`).
- `packaging/package.sh <os>` (bash, runs on all GitHub runners) → per OS:
  Windows `.msi` + `.zip`; macOS arm64 + x64 `.dmg` + `.zip`; Linux `.deb` + `.tar.gz`.
- PATH: the README shows the one-line step per OS for v0.1 (installer scripts that edit PATH later;
  jpackage has no option for it).
- `release.yml` on tag `v*`: matrix build → smoke test (start packaged app headless, `/api/course`,
  stop) → `SHA256SUMS` → `gh release create`. Actions pinned by SHA, `contents: write` on the
  release job only.

### 4. Docs + release
- README: what it is, hardware (8 GB RAM min, 16 GB for later modules; VT-x/AMD-V), install per OS,
  SmartScreen/Gatekeeper steps, first lab walkthrough with screenshots, troubleshooting.
- Security review of the release (security-reviewer), code review, tag `v0.1.0`.
- Manual install test on Windows here; macOS/Ubuntu via CI smoke tests (no hardware here) — noted
  as a gap in the release notes until someone runs them.

## Decisions to record (project.md §17)
- D15 CLI auto-starts the app as a background process from its own runtime; no daemon service.
- D16 One app image; `devlab` is the CLI and opens the UI with no arguments.

## What the manual Windows test found
- The MSI created no shortcuts: from `--app-image`, jpackage (JDK 25) loses an extra launcher's
  shortcut settings. The MSI is now built from the app definition, and `packaging/check-msi.ps1`
  checks the Shortcut table in CI.

## Risks
- jpackage MSI needs WiX on the runner (install via `dotnet tool` if missing); the `.zip` ships
  regardless.
- macOS x64 runner availability: use the current Intel label; if none, ship arm64 only + note.
- Windows: a child started from a console may die when the console closes; start it detached and
  test by hand.
