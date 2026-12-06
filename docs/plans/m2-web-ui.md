# Plan: M2 — Web UI

Status: **done 2026-12-06**. Verified end to end against a real Multipass VM (Windows 11, HCS):
open with token → cookie → start (SSE log) → check FAIL → solve in the WebSocket terminal (as
`learner`, resize reaches the PTY) → check PASS → map shows 100% → reset → check FAIL → stop all.
Headless Edge loads the lesson through the token redirect with no JavaScript errors.
Deviations: SSE timeout 45 min (VM creation can be slow); `deleteAllVms` added for Settings;
Multipass log lines are cleaned of ANSI codes and spinner characters.

## Goal
Done when: a new user can open the UI, pass Setup, start the sandbox lab, use the terminal, check,
reset, without touching a command line on the host.

## Design

### Wiring
- `config/CoreConfig`: one `DevlabCore` bean (`DevlabCore.create(home, content, settings::profile)`),
  closed on shutdown; `LabEngine` bean from it. `ContentDirs` comes from `devlab.content-dir` or is
  searched upward from the working folder (installed app: `<app>/content`, set by the launcher in M4).
- `settings/SettingsStore`: `~/.devlab/config.yaml` (`profile`, `language`), atomic writes like
  `ProgressStore`. The default profile comes from doctor's recommendation.

### Security (step 2.1, first, before any other page)
- `security/SessionToken`: 32 random bytes (base64url), created at startup. It is written to
  `~/.devlab/session.json` (`{port, token, pid}`, owner-only permissions) and deleted on clean
  shutdown.
- `security/TokenFilter` (order 1): if `?token=` matches (constant-time compare), it sets the cookie
  `devlab_session` (`HttpOnly; SameSite=Strict; Path=/`), then sends a 303 redirect to the same path
  without the token. Otherwise it requires the cookie, except for `/css/**`, `/js/**`, `/vendor/**`,
  `/favicon.ico`. A missing or wrong cookie returns 401 and a page explaining "open devlab from its
  app icon". The CLI may use `Authorization: Bearer <token>` on `/api/**` only.
- `security/HostHeaderFilter` (order 0): `Host` must be `127.0.0.1:<port>` or `localhost:<port>`,
  otherwise 421.
- `security/OriginFilter` (order 2): for non-GET/HEAD requests, `Origin` (or `Referer` when Origin is
  absent) must be `http://127.0.0.1:<port>` or `http://localhost:<port>`; requests with neither header
  are allowed only with the Bearer token (CLI). Otherwise 403.
- WebSocket: `HandshakeInterceptor` checks the cookie and Origin (always required), and validates
  `vm`.
- Port: 7777, else the next free port in 7778–7799. Picked before Spring starts by trying to bind
  127.0.0.1 (`PortPicker`), then passed as `server.port`.

### Pages and fragments (Thymeleaf, HTMX, Alpine; vendored, pinned in `static/vendor/VERSIONS.md`)
- `layout.html` (header: course / VMs / settings, language switch), `map.html`, `lesson.html`,
  `vms.html`, `setup.html`, `settings.html`; `fragments/{log-panel,check-results,hint,vm-table,error}.html`.
- Markdown is rendered by commonmark + GFM tables with **`escapeHtml(true)`** and safe links only
  (`sanitizeUrls`).
- i18n: `messages.properties` (en) and `messages_uz.properties`. Language comes from settings
  (cookie-free `LocaleResolver` backed by `SettingsStore`), falling back to English.
- Errors: `@ControllerAdvice` maps `LabNotFoundException` → 404 page, `JobBusyException` → 409 fragment
  linking to the running job, any `LearnerFacingException`/`VmException`/`SshException` → message,
  anything else → generic message plus the log file path. The stack trace goes to
  `~/.devlab/logs/app.log` (logback file appender) and never to the browser.

### Jobs in the UI
- `POST /labs/{id}/start|reset`, `POST /vms/stop-all` return the `log-panel` fragment, which opens
  `EventSource('/jobs/{id}/events')`.
- `JobController` `GET /jobs/{id}/events` → `SseEmitter` (timeout 30 min) subscribed via
  `JobManager.subscribe`. Events: `log` (one line, text-escaped by the client), `done` (status +
  message), then complete. Unsubscribe on completion, timeout or error.
- While a job runs, the lesson's buttons are disabled (Alpine state set by the panel; the server also
  answers 409).

### Terminal
- `TerminalWebSocketHandler` (`/ws/terminal?vm=&cols=&rows=`; binary + text frames).
  - Opening a connection calls `engine.openShell`. Keystrokes go to `ShellSession.write`. A JSON
    `{"type":"resize"}` message calls `resize`. Shell output is sent as binary frames through a
    `ConcurrentWebSocketSessionDecorator` (send-time limit 10 s, buffer 1 MB).
  - When the shell closes, the WebSocket closes with code 4000 and the reason "Session ended". When the
    WebSocket closes, the shell is closed.
- `static/js/app.js`: xterm + fit addon. One tab per lab VM. Resize on fit. Reconnect button.

## Steps
1. Security: token, `session.json`, the 3 filters, port picker, WS interceptor (no handler yet).
   **Security review.**
2. Layout, vendored JS/CSS + VERSIONS.md (with SHA-256), i18n, error handling, `SettingsStore`,
   `CoreConfig`.
3. Course map + lesson page + hints + check fragment.
4. Start/Reset/Stop-all + SSE log panel.
5. Terminal (WebSocket ↔ `ShellSession`, xterm.js tabs, resize, reconnect).
6. Setup page (with redirect when doctor has blocking failures), VMs page, Settings page, opening the
   browser on startup, and single instance (if `session.json` points to a live instance, open the
   browser there and exit).

## Tests
- Security:
  - no cookie → 401
  - `?token=` wrong → 401
  - right → cookie flags + redirect without the token
  - `Host: evil.com` → 421
  - POST with `Origin: http://evil.com` → 403
  - WS handshake without cookie or with a foreign Origin → rejected
  - static assets open
  - token never appears in logs
- Pages render with the fake engine (`@WebMvcTest`-style with a stub `LabEngine`). An uz request
  with a missing translation falls back to English.
- Start → 200 fragment; second start → 409 fragment. SSE stream delivers lines and `done`.
- Terminal handler with a fake `ShellOpener`: echo round trip, resize, close propagation both ways.
- Markdown with `<script>` is escaped.

## Risks
- SSE through HTMX: use a plain `EventSource` in `app.js` instead of the htmx SSE extension (one less
  vendored file).
- Browser opening on Linux without `Desktop` support: print the URL as a fallback.
