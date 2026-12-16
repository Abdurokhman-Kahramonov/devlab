Logs tell the story of single events. **Metrics** are numbers over time: how many, how fast, how full. In
this lesson you see what a metric looks like, how **Prometheus** collects them, and how you ask for a rate,
a sum and a percentage. Prometheus already watches itself, so there is something to play with; the server
and the shop are for the practice.

Press **Run it** to try each command in the terminal.

## What a metric looks like

Any program can offer its numbers on a web page, as plain text. Prometheus has such a page about itself:

```run
curl -s http://mon:9090/metrics | grep -v '^#' | head -n 5
```

Each line is one number: a **name**, perhaps some **labels** in `{ }`, and the value **now**. Here are the
requests that Prometheus has answered, one line for each combination of labels:

```run
curl -s http://mon:9090/metrics | grep '^prometheus_http_requests_total' | head -n 4
```

The page doesn't know what the number was a minute ago. To remember is Prometheus's job.

```quiz
What does a program have to do to be watched by Prometheus?
- [x] Show its current numbers on a web page
- [ ] Send an e-mail every minute
- [ ] Keep a history of all its numbers
> Prometheus comes and reads the page again and again. It keeps the history.
```

## Prometheus comes and asks

Prometheus **fetches** (people say *scrapes*) the page of every program in its configuration, every few
seconds:

```run
cat /etc/prometheus/prometheus.yml
```

`scrape_interval` says how often. Each entry in `scrape_configs` is a **job**: a name, and one or more
**targets** (host and port). The path is `/metrics`, unless `metrics_path` says something else.

Not every program has such a page. For those, a small helper next to them translates: an **exporter**.
`node_exporter` does it for a Linux server ("node"): CPU, memory, disk, network.

Is a target reachable? The metric `up` is 1 for yes and 0 for no. Prometheus writes it itself at every visit:

```run
promtool query instant http://mon:9090 'up'
```

```quiz
`up{job="shop"}` is 0. What do you know?
- [x] Prometheus couldn't fetch the shop's numbers at its last visit
- [ ] The shop has no customers
- [ ] The shop is certainly broken
> It may also be a wrong port or path in the configuration. The page "Target health" tells the reason.
```

## Ask with PromQL

A name gives the latest value of each line. This one is the memory of Prometheus itself, in bytes:

```run
promtool query instant http://mon:9090 'process_resident_memory_bytes'
```

You can calculate. In megabytes:

```run
promtool query instant http://mon:9090 'process_resident_memory_bytes / 1024 / 1024'
```

Two metrics work as well. How many of its allowed files does it have open, in percent?

```run
promtool query instant http://mon:9090 '100 * process_open_fds / process_max_fds'
```

Labels in `{ }` pick some of the lines:

```run
promtool query instant http://mon:9090 'prometheus_http_requests_total{handler="/metrics"}'
```

A value that goes up and down, like memory, is called a **gauge**. It answers "how much now?" directly.

## Counters and rate

`prometheus_http_requests_total` is different: it only ever goes **up**, since the program started. It is a
**counter**. "84 120 requests since Tuesday" doesn't help anybody. You want to know how many **per second**:

```run
promtool query instant http://mon:9090 'rate(prometheus_http_requests_total{handler="/metrics"}[1m])'
```

`[1m]` means: look at the values of the last minute. `rate` takes the increase and divides it by the time.
Prometheus visits itself every 5 seconds, so you see about 0.2 per second. When a program restarts, its
counter starts at 0 again; `rate` knows that and doesn't get confused.

```quiz
Which metric needs `rate()`?
- [x] Requests answered since the start
- [ ] Free memory
- [ ] The temperature of the CPU
> Only counters. The rate of a gauge makes no sense.
```

## Add up

A counter with labels gives many results: one for each page and status code. `sum` makes one number:

```run
promtool query instant http://mon:9090 'sum(rate(prometheus_http_requests_total[1m]))'
```

`sum by (label)` keeps one label apart. Requests per second for each status code:

```run
promtool query instant http://mon:9090 'sum by (code) (rate(prometheus_http_requests_total[1m]))'
```

Always **first** `rate`, **then** `sum`. The other way round, a restart of one program would look like a
jump in all of them.

```quiz
You want the requests per second of all shop servers together, for each path. Which query?
- [x] `sum by (path) (rate(requests_total[1m]))`
- [ ] `rate(sum by (path) (requests_total)[1m])`
- [ ] `sum(requests_total) by rate(path)`
```

## Change the configuration safely

It is YAML: the spaces count. So let `promtool` read it before Prometheus does:

```run
promtool check config /etc/prometheus/prometheus.yml
```

Then `sudo systemctl reload prometheus` takes the new file without losing a second of data. With a broken
file it keeps the old configuration and complains in its log (`journalctl -u prometheus`).

One more thing: these pages have no password. An exporter that listens on all addresses tells everybody
in the network about your server. `ss` shows who listens where:

```run
ss -ltn | grep -E ':(8080|9090|19090) '
```

`127.0.0.1:…` (Java writes it as `[::ffff:127.0.0.1]:…`) can only be reached from this machine, and that is enough
when Prometheus runs on it too. `0.0.0.0:…` is open to the network: here it's the page for your browser.

## What you learned

| Command | What it does |
|---|---|
| `curl -s ADDRESS/metrics` | What a program tells about itself |
| `promtool query instant URL 'up'` | Which targets can be reached |
| `rate(COUNTER[1m])` | Per second, over the last minute |
| `sum by (LABEL) (…)` | Add up, one number per value of the label |
| `promtool check config FILE` | Is the configuration all right? |

Now open **Practice**: Prometheus knows only itself, and the boss has questions.
