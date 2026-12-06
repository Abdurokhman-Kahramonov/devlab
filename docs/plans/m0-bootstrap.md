# Plan: M0 — Repo bootstrap

## Goal
Done when: `mvn verify` passes locally and in CI; app starts and serves a "Hello devlab" page on `127.0.0.1:7777`.

## Design
- Parent POM `dev.devlab:devlab-parent` (parent `spring-boot-starter-parent` 4.2.0, Java 25,
  Maven enforcer `[25,)`, Spotless + google-java-format `check` bound to `verify`, surefire excludes
  `@Tag("vm")` unless `-Pvm-tests`).
- `devlab-core`: `Devlab` constants (`NAME`, `DEFAULT_PORT`, `version()` from the jar manifest).
- `devlab-app`: `DevlabApplication`, `web/PageController` (`GET /` → `index.html`),
  `config/LoopbackOnlyCustomizer` (forces 127.0.0.1, lowest precedence so it runs after Boot's
  own customizers), `application.yaml` (127.0.0.1:7777, no stack traces in error pages).
- `devlab-cli`: picocli `DevlabCli` with `--help` / `--version`.

## Files
- create: `pom.xml`, `devlab-{core,app,cli}/pom.xml` and sources above
- create: `.gitattributes`, `.editorconfig`, `.gitignore`, `LICENSE`, `LICENSE-CONTENT`, `README.md`,
  `CONTRIBUTING.md`, `CLAUDE.md`, `.claude/agents/*`, `.github/workflows/build.yml`
- delete: Spring Initializr scaffold (`src/`, `HELP.md`)

## Tests
- Hello page: real HTTP GET on 127.0.0.1 returns 200 + "Hello devlab".
- Started with `server.address=0.0.0.0`, the Tomcat connector is still bound to 127.0.0.1.
- Customizer unit test (sets 127.0.0.1, lowest precedence).
- CLI `--version` exits 0, unknown option exits non-zero.
- Manual: `java -jar` with `--server.address=0.0.0.0`: listens on 127.0.0.1:7777 only, not reachable
  via the LAN IP.

## Result (2026-12-06)
All of the above pass locally on Windows 11 with Temurin 25.0.5.1. CI: see first `build` run.
