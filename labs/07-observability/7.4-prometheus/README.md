# Measure the server and the shop

"How busy is the shop right now? Does the server have enough memory for Christmas?" At Acme Tea Co.
nobody can answer. Logs tell what happened to *one* request; these questions need **numbers over time**.

**Prometheus** runs on this VM (`prometheus.service`). Every few seconds it fetches the current numbers
from the programs it knows, and keeps them. So far it knows only itself. Two sources are missing:

| Source | Address | State |
|---|---|---|
| the **server**: CPU, memory, disk | `http://127.0.0.1:9100/metrics`, from **node_exporter** | only the program is there: `/usr/local/bin/node_exporter` |
| the **shop** | `http://127.0.0.1:8080/actuator/prometheus` | ready, but nobody asks |

## Your task
1. Run node_exporter as the service **`node_exporter`**: with its own system user `node_exporter`, starting at
   boot, and listening on **127.0.0.1** only. It has no password, and the numbers of your server are nobody
   else's business. (`node_exporter --help` shows its options.)
2. Let Prometheus fetch both sources **every 5 seconds**: the job **`node`** for the server and the job
   **`shop`** for the shop. Its configuration is `/etc/prometheus/prometheus.yml`.
3. Answer with **PromQL**, Prometheus's language. Write one query into each file:

   | File | Question |
   |---|---|
   | `~/answers/memory.promql` | How much of the server's memory is still **available**, in percent (0–100)? |
   | `~/answers/rate.promql` | How many requests per second did the shop answer in the last **minute**, all together, as one number? |
   | `~/answers/status.promql` | The same, but one number **per `status`** |

   The shop counts its requests in `http_server_requests_seconds_count`. Count all of them, also
   Prometheus's own.

The button **Open Prometheus** shows its page: try your queries there, as a table or a graph.

## Done when
- node_exporter runs as a service with its own user, starts at boot and can't be reached from outside.
- Both jobs are **up** in Prometheus, every 5 seconds.
- When node_exporter stops, Prometheus notices. The check stops it for a moment, and starts it again.
- Your three queries give the right numbers. The check runs them.

## Commands you'll use
`sudo useradd --system`, `sudo nano`, `sudo systemctl`, `curl`, `promtool check config`,
`promtool query instant`, `ss -ltn`.
