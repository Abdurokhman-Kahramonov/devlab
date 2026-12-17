# A dashboard that survives

Acme Tea Co. had a beautiful dashboard once. Somebody clicked it together in one long evening. Then the
server broke, and the dashboard was gone with it.

This time it lives in **files**: they can be copied, put into Git, and a new Grafana builds the same
dashboard from them by itself. Prometheus already watches the shop. **Grafana** runs too
(`grafana-server.service`), but it is empty.

Press **Open Grafana** and log in with `learner` / `learner-devlab`. (Keep this password: the check uses it.)

## Your task
1. Connect Grafana to Prometheus (`http://127.0.0.1:19090`) with a **file** in
   `/etc/grafana/provisioning/datasources/`.
2. Make a dashboard called **`Shop`** with these four panels. Each one has one query that draws **one line**:

   | Title | Shows |
   |---|---|
   | `Requests` | answers of the shop per second, all together |
   | `Errors` | how many **percent** of all answers are errors of the shop itself: status 500 to 599 |
   | `p95` | 95 % of the answers are at least as fast as this: the 95th percentile of the duration, over all paths |
   | `Memory` | memory that Java uses in its **heap** |

   Look at the last **minute** (`[1m]`) wherever a query needs a time window. Give `Errors`, `p95` and
   `Memory` the right **unit**, so that the axis says `5%`, `12 ms` and `90 MiB` and not `0.05`, `0.012` and
   `94371840`.
3. Put the dashboard as a JSON file into the folder **`/etc/grafana/dashboards/`** (make it), and tell Grafana
   with a file in `/etc/grafana/provisioning/dashboards/` to load that folder.

You may write the JSON by hand, or click the dashboard together and then save what you clicked as the file.

The shop's numbers: `http_server_requests_seconds_count` (a counter, with the label `status`),
`http_server_requests_seconds_bucket` (how many answers were faster than `le` seconds) and
`jvm_memory_used_bytes` (with the label `area`).

## Done when
- The running Grafana shows the dashboard `Shop` **from your files**.
- A second, empty Grafana that gets only your files shows the same dashboard. (The check starts one.)
- Each panel shows the right number, with the right unit (percent, time, bytes). The check makes the shop slow and faulty for a moment and compares.
  That takes about a minute.

## Commands you'll use
`sudo nano`, `sudo mkdir`, `sudo systemctl restart grafana-server`, `journalctl -u grafana-server`, `curl`, `jq`.
