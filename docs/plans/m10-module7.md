# Plan: M10 — Module 7 "Observability" → v0.6

**Done (2026-12-17):** v0.6.0 released (steps 1–8 below). Open for later: the Alertmanager finding of step 8.

Status: **approved by the owner (2026-12-16)**, with D52–D57 as below. The owner said yes to v0.6.0 on
2026-12-17 ("yes, let's goo").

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

**D53 — How the tools run.** As systemd services from pinned binaries (SHA-256), installed in `clean` with
the smallest configuration that starts (node_exporter only as a program): the learner writes the part that
the lab teaches. *Instead:* Docker Compose is quicker to start,
but reading the host's journal and metrics from a container needs extra mounts that distract.
Grafana's and Loki's licence is AGPL-3.0: the VM downloads them from their makers, devlab
doesn't redistribute them (as §4 asks).

**D54 — shop learns to log requests.** Today shop writes one line per order and none per request. New, off by
default (`LOG_REQUESTS=true`): one line per request with method, path, status, duration and a request
id, and the same id on every other line of that request. shop also logs why it refuses an order, its
durations get buckets (for p95), and injected errors count under the path they hit. Needs `apps-v0.6.0`; older labs keep their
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
(`--web.cors.origin`); it gets a pattern that matches nothing. Loki, Alloy and the exporters listen on 127.0.0.1 only; for node_exporter that is part of 7.4's task.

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
| 7.1-where-logs-go | easy / 30 | `k8s`; 1.7, 3.1, 4.1 | Three sick things: a service, a container, a pod that restarts | Find each one's reason in its own log (`journalctl`, `docker logs`, `kubectl logs --previous`); write the answers down; limit the size of Docker's logs and of the journal | The three answers; a new container's log has a limit; the journal has one, and still holds the lines that setup wrote |
| 7.2-json-logs | easy / 35 | `mon`; 1.6, 7.1 | shop logs plain text; a customer complains: the same order fails again and again (`customers` keeps trying) | Switch shop to JSON with a line per request; find the failing request with `jq` and follow its id to the reason; count the errors per path of one given minute | Every new line is JSON with a request id; the check's own request is in the log; the answers match the log |
| 7.3-loki-alloy | medium / 45 | `mon`; 7.2 | Loki runs and is empty; Alloy is installed without a configuration | Ship shop's journal and nginx's access log to Loki with few, sensible labels; answer questions with LogQL | The check's own request is in Loki within 30 s, from both sources; level and path can be asked for; the request id is **not** a label; still shipping after a restart, nothing twice |
| 7.4-prometheus | medium / 40 | `mon`; 1.6 | Prometheus watches only itself; node_exporter only as a file | Run node_exporter as a service with its own user, on 127.0.0.1 only; scrape it and shop every 5 s; answer questions with PromQL | Both targets up; the service isn't root and starts at boot; numbers equal the check's own; a stopped exporter shows up as down |
| 7.5-grafana-dashboard | medium / 50 | `mon`; 7.4 | Grafana without a data source | Data source and a dashboard **from files** (provisioning): requests per second, share of errors, p95 duration, memory of the JVM | After Grafana restarts with an empty database the dashboard is back; each panel's query gives the value that the check measured under its own load |
| 7.6-alerts | hard / 50 | `mon`; 7.4 | Prometheus and Alertmanager run without rules; a receiver that writes down what it gets | Alerts for "shop is down", "too many errors" and "disk is nearly full"; route them, group them, no alarm for a short hiccup | The check's errors arrive as one message and later as "resolved"; with made-up series (`promtool test rules`): silent for a hiccup, "down" and "disk" fire in time |
| 7.7-api-is-slow (B) | boss / 60 | `mon`; 7.3, 7.5, 7.6 | "The API is slow." Everything from 7.3–7.6 is ready; several things look strange, not all of them matter | Find the causes from dashboards and logs only, fix them, write a short report with the panel that proved each one | shop is fast again under the check's load and stays so; the causes are gone for good (also after a restart); the report names them; what looked strange but was fine is untouched |

**How the harder checks work** (from the review of this plan):
- **7.1:** a size limit makes journald delete old files, so the limit that the README asks for lies well above
  what is there. Docker has to restart for its limit, and the cluster with it: step 4 measures whether
  `kubectl logs --previous` still shows the reason afterwards.
- **7.3:** labels are asked for with Loki's `/labels` and `/series`, because query results mix in other fields.
- **7.5:** the README fixes the panels' titles, units, the window (1 minute) and that all requests count. The
  check stops `customers`, sends its own steady load for longer than the window, and compares with a stated
  tolerance (p95 from buckets is an estimate). "From files" is tried in a second Grafana on another port with an
  empty data folder, never by touching the learner's database. Dashboard variables get their current value.
- **7.6:** short times, fixed by the README: scrape and evaluation 5 s, `for` 15 s, `group_wait` 5 s,
  `group_interval` 10 s, with what real ones look like. Budget: 40 s until the message, 60 s until "resolved".
  The hiccup, "shop is down" and the disk are tested with made-up series, without waiting and without filling a disk.
- **7.7:** three causes that come back after a restart, because they are in the configuration or the database, each
  in another part and each seen in another tool:
  1. nginx's `upstream shop` still has a second server `192.0.2.20` (a dummy interface swallows the packets, so
     every second request waits for `proxy_connect_timeout 2s`). Seen: nginx's duration vs. the shop's, `nginx-errors`.
  2. The "nightly" report timer runs every minute (`*:*:03`) and locks `products` for 14 s. Seen: teeth on the
     shop's duration, PostgreSQL's `still waiting for … Lock`, `{app="nightly-report"}`.
  3. A trigger writes every order into `stock_log` (6 million rows) and looks up the last row of the product,
     without an index: ~0.3–1 s per order. Seen: the duration per path, PostgreSQL's `auto_explain` with
     `Seq Scan on stock_log`. Fix: an index on `(product_id, id)`; deleting rows or the trigger is refused.
  Decoys that must stay: the backup (nice 19, CPU quota 80 %), customers with an old link (404), Java's heap zigzag.
  Measured and dropped: a heap of 36 MB and a pool of two connections didn't slow this shop down; with a pool of one
  it doesn't start (Flyway needs two). `/chaos/leak` is not used: a restart would hide it.
  The check (~100 s) restarts shop and nginx and is a customer for 75 s: nobody > 1 s, an order < 0.15 s (~0.017 s with
  the index, 0.27–0.9 s without), nginx sends no request elsewhere (error.log, `nginx -T`), backup,
  report (at 03:00), customers (with the old link) and stock log (every order, right balance, no row
  deleted) still work, and the report names the three causes with queries that find data.
  On purpose, the proofs are only checked for "finds real data" (a real metric, or log lines; three different
  ones), not for their meaning: a person reads the report, the check only stops empty ones.

## CI
A Module 7 job appears in `labs-e2e` by itself. `mon` and `k8s` don't run at the same time. New shared files get
their owners in `labs-e2e-modules.py`.

## Steps (one PR each, in order)
1. **project.md**: D52–D57, the Module 7 table, `guard.sh` in its own file.
2. **shop** (D54): request log and id, the reason of a refused order, duration buckets, injected errors
   under their path; a test for each; then `apps-v0.6.0`.
3. **`mon` VM + spike** (security review). Measured: (a) memory with everything
   running and after an hour of traffic; (b) all back after a restart and after restoring `clean`,
   also with a new address; (c) time from a log line to Loki and from an error to the alert; (d) first
   boot: time and download; (e) that Prometheus answers no other website; (f) which labels Loki reports.
   *Stop and ask again* if 4 GB isn't enough (D52) or a check needs more than 3 minutes (D56).
   **Measured 2026-12-16** (Windows 11, Hyper-V; the same rules and times as planned for 7.6):

   | Question | Result |
   |---|---|
   | (a) memory, everything on | 1.2 of 4 GB; shop 356 MB, Grafana 315, Alloy 212, Loki 151, Prometheus 93, PostgreSQL 51. Disk 5 GB. After an hour of traffic (solved 7.7: everything on, plus the backup and 6 M rows): 1.52 GB used (1.49 at the start), 2.4 GB available; shop 370 MB, Grafana 301, Loki 86 (+6), Prometheus 77 (+15); PostgreSQL's 1.3 GB is page cache. Steady, no swap. |
   | (b) restart | all 14 services back, shop answers 34 s after boot; after a snapshot and with a new address lab 7.2 works; `devlab_mon_reset` 14 s, starting all tools 17 to 27 s |
   | (c) log line to Loki | 0.4 to 1.3 s |
   | (c) errors to the message / "resolved" | 30 s / 30 s |
   | (c) shop down to the message / "resolved" | 22 s / 10 s; a pause of 8 s: no message |
   | (d) first boot | 9 and 12 minutes (the second from zero, with the published shop.jar), mostly downloads (0.8 GB) |
   | (e) other websites | no `Access-Control-Allow-Origin` from any tool (the API of Alertmanager does send one: see step 8); Alertmanager refuses a form's POST (415); foreign host names 403 |
   | (f) Loki's labels | `app`, `level`, and by itself `job` (Alloy), `filename`, `service_name` |
   | A second Grafana with an empty data folder | ready after 10 s, with the data sources from files |

   So D52 and D56 hold so far. Grafana's package looks for its own Prometheus and Loki plugins in the data folder;
   `grafana.ini` names the installed copy instead, or a reset would take them away.
4. **Labs 7.1, 7.2.** Measured: also after Docker restarted, the mailer's reason can always be read, since it
   breaks again and again. While it runs, with `--previous`; during the pause between two starts (`Error`,
   `CrashLoopBackOff`) only without it. The lesson teaches both.
5. **Labs 7.3, 7.4.**
6. **Labs 7.5, 7.6.**
7. **Lab 7.7** (boss), as described in the 7.7 paragraph under "Labs" above.
8. **Release v0.6.0**: notes, README, both labs by hand, tag after the owner's yes.
   *Status (2026-12-17):* every lab merged with `tester` and `code-reviewer` before its merge (#84–#87), and the
   labs-e2e Module 7 job green on each. Locally (Windows 11, HCS, Multipass 1.17) every lab passed solved,
   solved twice, wrong solutions and the tutorials on the spike VMs. Security review of everything since
   0.5.1: OK to release; one low finding for later: Alertmanager answers with `Access-Control-Allow-Origin: *`,
   and the guard lets IP addresses through, so a website that guesses the VM's address could read or
   silence the lab's alerts in that VM (nothing on the computer). Fix: hide the header in the guard and
   refuse a foreign `Origin`. By hand with the packaged 0.6.0 app image (own data folder, its CLI, a new VM
   `devlab-mon`): doctor all OK; **7.5** start 1126 s (creates `mon`) → 1/9 → solved → 9/9 → reset 76 s → 1/9;
   **7.7** start 112 s → 6/11 → solved → 11/11 → reset 123 s → 6/11.
   *Released (2026-12-17):* tag `v0.6.0` → `release.yml` built, smoke-tested and published all eight
   packages and `SHA256SUMS`; the downloaded files all match it, and the Windows zip starts, says
   0.6.0 and lists 52 labs.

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
