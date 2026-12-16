# Plan: M10 — Module 7 "Observability" → v0.6

Status: **approved by the owner (2026-12-16)**, with D52–D57 as below. v0.6.0 itself is published after a
separate yes.

## Goal
Learners find out what a running system does without guessing: they read its logs in every place
they can be, ship them to one place, collect numbers, draw a dashboard, get told when something
breaks, and finally find the cause of a slow shop from the dashboards alone. Seven labs, released as
**v0.6**. (Module 6, the cloud, comes later: it needs the learner's own accounts and the most safety work, §14.)

**Done when:**
- every Module 7 lab (7.1–7.7) passes the real-VM cycle `start → check FAIL → solve → check PASS →
  reset → check FAIL` in the `labs-e2e` Module 7 job, and locally (Windows/HCS); Modules 1–5 stay green;
- `devlab lint` and shellcheck are green;
- every lab has `TUTORIAL.md`, `README.md`, 3 hints and `solution/`; every `run` command of every
  tutorial has been run on a real VM as `learner`;
- every lab was tried by `tester` and every PR was read by `code-reviewer` **before** its merge (new
  rule in CLAUDE.md), and `security-reviewer` has seen the VM and the web pages;
- `apps-v0.6.0` and v0.6.0 are published, and 7.5 and 7.7 were done by hand with the packaged app on
  Windows. macOS/Linux as in D25.

## Decisions

**D52 — Where it runs.** One new VM, `mon` (4 CPU / 4 GB / 25 GB), for 7.2–7.7. 7.1 uses the VM `k8s` of
Module 4, which already has journald, Docker and a cluster. *Instead:* a server and a separate
monitoring server are closer to real life, but two VMs don't fit next to a browser on a computer with
8 GB, and the configuration the learner writes is nearly the same.

**D53 — How the tools run.** As systemd services from pinned binaries (SHA-256), installed in `clean` but
not configured: the learner writes the configuration. *Instead:* Docker Compose is quicker to start,
but reading the host's journal and metrics from a container needs extra mounts that distract.
Grafana's and Loki's licence is AGPL-3.0: the VM downloads them from their makers, devlab
doesn't redistribute them (as §4 asks).

**D54 — shop learns to log requests.** Today shop writes one line per order and none per request. New, off by
default (`LOG_REQUESTS=true`): one line per request with method, path, status, duration and a request
id, and the same id on every other line of that request. Needs `apps-v0.6.0`; older labs keep their
pinned jar. *Instead:* nginx's access log would do without a change to shop, but then no id connects a
request with what the app did.

**D55 — Traffic.** A small service `customers` in the VM visits the shop and orders tea all the time. Without
traffic every graph is a flat line. It is ours, so that a check knows what the true numbers are.

**D56 — How checks prove it.** As D48: by result, not by the text of a file. A check asks Prometheus, Loki,
Grafana and Alertmanager over their APIs; it runs the queries of the learner's dashboard itself and
compares the answer with what it measured; it causes a small incident of its own (errors, a stopped
service), waits for the alert, and takes the incident back in a `trap` that also repairs an interrupted check.
*Cost:* alert labs take 1–2 minutes to check.

**D57 — Web pages.** Grafana, Prometheus and Alertmanager open in the learner's browser at the VM's address,
behind the guard of D51, which moves into its own file `vm-lib/guard.sh`. Prometheus and Alertmanager have no
login at all, so they need it even more; Prometheus also lets every website read its API by default
(`--web.cors.origin`), which is switched off. Loki, Alloy and the exporters listen on 127.0.0.1 only.

## The VM `mon`

| Part | Version (2026-12-16) | Download (amd64) |
|---|---|---|
| Prometheus | 3.13 (the line with long-term support) | ~110 MB |
| Alertmanager | 0.35.1 | 40 MB |
| node_exporter | 1.13.1 | 12 MB |
| Loki + logcli | 3.7.11 | 46 + 37 MB |
| Grafana Alloy | 1.23.0 (Promtail, its predecessor, reached its end of life in March 2026) | 139 MB |
| Grafana OSS | 13.4.0 `.deb` | 391 MB |
| Java, PostgreSQL, nginx | Ubuntu's archive | ~100 MB (estimate) |
| shop | `apps-v0.6.0` | as today |

About 0.9 GB once, like `ci`.

## Labs (refined §13 table)

| ID | Level / min | VM, needs | Start state | Task | Check verifies |
|---|---|---|---|---|---|
| 7.1-where-logs-go | easy / 30 | `k8s`; 1.7, 3.1, 4.1 | Three sick things: a service, a container, a pod that restarts | Find each one's reason in its own log (`journalctl`, `docker logs`, `kubectl logs --previous`); write the answers down; limit the size of Docker's logs and of the journal | The three answers; a new container's log has a limit; the journal has a limit; nothing was deleted to get there |
| 7.2-json-logs | easy / 35 | `mon`; 1.6, 7.1 | shop logs plain text; a customer complains about one order that failed | Switch shop to JSON with a line per request; find the failed request with `jq` and follow its id; count errors per path | Every new line is JSON with a request id; the check's own request is in the log; the answers match the log |
| 7.3-loki-alloy | medium / 45 | `mon`; 7.2 | Loki runs and is empty; Alloy is installed without a configuration | Ship shop's journal and nginx's access log to Loki with few, sensible labels; answer questions with LogQL | The check's own request is in Loki within 30 s, from both sources; level and path can be asked for; the request id is **not** a label; still shipping after a restart, nothing twice |
| 7.4-prometheus | medium / 40 | `mon`; 1.6 | Prometheus without targets; node_exporter only as a file | Run node_exporter as a service with its own user; scrape it and shop every 5 s; answer questions with PromQL | Both targets up; the service isn't root and starts at boot; numbers equal the check's own; a stopped exporter shows up as down |
| 7.5-grafana-dashboard | medium / 50 | `mon`; 7.4 | Grafana without a data source | Data source and a dashboard **from files** (provisioning): requests per second, share of errors, p95 duration, memory of the JVM | After Grafana restarts with an empty database the dashboard is back; each panel's query gives the value that the check measured under its own load |
| 7.6-alerts | hard / 50 | `mon`; 7.4 | Prometheus and Alertmanager run without rules; a receiver that writes down what it gets | Alerts for "shop is down", "too many errors" and "disk is nearly full"; route them, group them, no alarm for a short hiccup | `promtool` is happy; the check's errors arrive as one message and later "resolved"; a hiccup of a few seconds doesn't; the disk alert fires before the disk is full |
| 7.7-api-is-slow (B) | boss / 60 | `mon`; 7.5, 7.6 | "The API is slow." Everything from 7.3–7.6 is ready; several things look strange, not all of them matter | Find the causes from dashboards and logs only, fix them, write a short report with the panel that proved each one | shop is fast again under the check's load and stays so; the causes are gone for good (also after a restart); the report names them; what looked strange but was fine is untouched |

7.7's causes come from what shop can really suffer from: too few database connections, memory that only grows,
a lock in PostgreSQL. The exact mix is decided in step 7 and then written down here.

## CI
A Module 7 job appears in `labs-e2e` by itself. `mon` and `k8s` don't run at the same time. New shared files get
their owners in `labs-e2e-modules.py`.

## Steps (one PR each, in order)
1. **project.md**: D52–D57, the Module 7 table, `guard.sh` in its own file.
2. **shop: request log and id** (D54), tests, then `apps-v0.6.0`.
3. **`mon` VM + spike** (security review). Measure and write down here: (a) memory with everything
   running and after an hour of traffic; (b) all back after a restart and after restoring `clean`,
   also with a new address; (c) time from a log line to Loki and from an error to the alert; (d) first
   boot: time and download; (e) that shop's durations can give a p95 (its histogram has to be switched on).
   *Stop and ask again* if 4 GB isn't enough (D52) or a check needs more than 3 minutes (D56).
4. **Labs 7.1, 7.2.**
5. **Labs 7.3, 7.4.**
6. **Labs 7.5, 7.6.**
7. **Lab 7.7** (boss).
8. **Release v0.6.0**: notes, README, both labs by hand, tag after the owner's yes.

Each lab step ends as in Module 5: solved twice, every tutorial command run as `learner`, likely wrong
solutions tried, the check killed half way; and, new, `tester` and `code-reviewer` before the merge.

## Risks
- **Memory:** users report 1.5 GB for a small Loki that just runs. If the spike shows the same here, Loki gets
  limits, or 7.5–7.7 run without it.
- **Download size:** Grafana alone is 391 MB; on a slow connection the first Start takes long
  (limit 30 minutes, D41).
- **Slow alerts:** "for 1 minute" plus grouping adds up; the labs use short times and say what real ones are.

Sources: [From Promtail to Alloy](https://grafana.com/docs/alloy/latest/set-up/migrate/),
[Prometheus versions](https://endoflife.date/prometheus),
[Prometheus release cycle](https://prometheus.io/docs/introduction/release-cycle/),
[Loki's storage](https://grafana.com/docs/loki/latest/configure/storage/),
[Loki's memory in a small setup](https://community.grafana.com/t/loki-monolithic-memory-consumption/112032),
release pages of each tool on GitHub (versions and sizes).
