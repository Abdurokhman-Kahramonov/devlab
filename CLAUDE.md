# CLAUDE.md

`project.md` is the single source of truth. Read it before any task. The roadmap and per-milestone
plans live in `docs/plans/`.

## Rules (project.md Section 16)
1. Work milestone by milestone (project.md Section 14). Before coding, restate the milestone's "Done when" and list the files you'll create/change.
2. Keep PRs small: one feature per branch, tests included, CI green before merge.
3. Never add npm, Node, a frontend build step, Tailwind, React, or a database. Frontend = Thymeleaf + HTMX + Alpine + xterm.js, vendored.
4. Never run lab `setup.sh` / `check.sh` / `solve.sh` on the host. Only inside VMs over SSH.
5. Never bind the server to anything other than `127.0.0.1`. Never remove the token/Host/Origin checks (or `LoopbackOnlyCustomizer`).
6. All VM operations go through `VmProvider`; all remote commands through `RemoteExec`. No ad-hoc `ProcessBuilder` or SSH code elsewhere.
7. Lab content changes must pass `devlab lint` and shellcheck. Scripts use LF line endings and `#!/usr/bin/env bash`.
8. Prefer the standard Spring/Java way over clever code. Explain any non-obvious design choice in a short comment or the PR description.
9. When a decision isn't covered in project.md, propose it, explain the trade-off in 2–3 lines, and wait for approval before building on it. Then update project.md.
10. Keep project.md up to date: when something is decided or changes, edit the relevant section in the same PR.

## Team (subagents in `.claude/agents/`)
`architect` (plans) → `senior-developer` (Java/UI) or `lab-author` (labs/vms) → `tester` →
`code-reviewer`, plus `security-reviewer` for anything touching the server, token, WebSocket, SSH,
processes, paths or CI, and `release-engineer` for workflows and packaging.

These agents may always be started, without asking first. No PR is merged before `code-reviewer` has
reviewed its final state and its findings are fixed or answered in the PR.

## Build
- JDK 25 required (the Maven enforcer fails the build otherwise). On the main Windows dev machine
  JDK 25 lives in `~/.jdks/jdk-25.0.5.1+2`; the default `JAVA_HOME` there is still 17, so set it per shell:
  `export JAVA_HOME="$HOME/.jdks/jdk-25.0.5.1+2"` (bash) or `$env:JAVA_HOME="$HOME\.jdks\jdk-25.0.5.1+2"` (PowerShell).
- `./mvnw -B verify` builds, tests and checks formatting. `./mvnw spotless:apply` fixes formatting.
- Tests tagged `@Tag("vm")` need real Multipass and are excluded by default; run with `-Pvm-tests`.
- Spring Boot 4.x: Jackson 3 (`tools.jackson.*`), and many classes moved packages compared to Boot 3
  (e.g. `org.springframework.boot.web.server.WebServerFactoryCustomizer`,
  `org.springframework.boot.tomcat.TomcatWebServer`). Check the jar before guessing.
