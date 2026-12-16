Prometheus has the numbers, but a row of numbers tells you little. A **dashboard** shows at a glance whether
all is well. In this lesson you meet **Grafana**, give it a data source and a dashboard **as files**, and
learn which number describes "how slow are we" honestly. You practise with Grafana's own made-up test data;
the real shop is for the practice.

Press **Run it** to try each command in the terminal.

## What Grafana is

Grafana draws. It doesn't collect or keep numbers itself: it asks others, its **data sources**, such as
Prometheus for metrics and Loki for logs. It runs already:

```run
curl -s http://mon:3000/api/health
```

Which data sources does it know? None: the list is empty.

```run
curl -s -u learner:learner-devlab http://mon:3000/api/datasources
```

```quiz
You delete Grafana. What happens to the metrics of last week?
- [x] Nothing: Prometheus has them
- [ ] They are gone
- [ ] Grafana sends them to Prometheus first
> Grafana only shows them.
```

## A data source from a file

You could click: *Connections → Add data source*. The result is stored in Grafana's own database, and is
lost with it. Grafana also reads **files** when it starts. This is called **provisioning**:

```run
ls /etc/grafana/provisioning
```

Here is a file for the test data that comes with Grafana:

```run
printf '%s\n' 'apiVersion: 1' 'datasources:' '  - name: Practice' '    uid: practice' '    type: grafana-testdata-datasource' | sudo tee /etc/grafana/provisioning/datasources/practice.yml
```

`uid` is a short name that never changes; dashboards use it to say where their numbers come from. A real
source also needs its address, in a line `url:`.

## A dashboard from a file

A dashboard is **JSON**: a title and a list of **panels**. Every panel has a place in the grid (`gridPos`;
the page is 24 wide), a data source, and **targets**: its queries. Make a folder for dashboards and put a small
one into it:

```run
sudo mkdir -p /etc/grafana/practice
```

```run
echo '{"uid":"practice","title":"Practice","schemaVersion":41,"panels":[{"id":1,"title":"Visitors","type":"timeseries","gridPos":{"x":0,"y":0,"w":12,"h":8},"datasource":{"type":"grafana-testdata-datasource","uid":"practice"},"fieldConfig":{"defaults":{"unit":"short"},"overrides":[]},"targets":[{"refId":"A","scenarioId":"random_walk"}]}]}' | jq . | sudo tee /etc/grafana/practice/practice.json
```

Grafana doesn't look into that folder yet. A second small file, the **provider**, tells it to:

```run
printf '%s\n' 'apiVersion: 1' 'providers:' '  - name: practice' '    type: file' '    options:' '      path: /etc/grafana/practice' | sudo tee /etc/grafana/provisioning/dashboards/practice.yml
```

Now restart Grafana, and wait until it answers:

```run
sudo systemctl restart grafana-server; until curl -fs -o /dev/null http://mon:3000/api/health; do sleep 1; done; echo ready
```

```run
curl -s -u learner:learner-devlab http://mon:3000/api/search | jq -r '.[].title'
```

Open the **Practice** tab above and press **Open Grafana** there (login `learner` / `learner-devlab`). The
dashboard *Practice* is in the list. Try to change and save it: Grafana refuses, because the file is the truth.

```quiz
Why keep a dashboard in a file?
- [x] It can go into Git, and a new server gets the same dashboard by itself
- [ ] Grafana draws it faster
- [ ] Files are the only way to make a dashboard
```

## From clicking to a file

Nobody likes to write long JSON by hand. Most people click a dashboard together, and then ask Grafana for
its JSON. The same request works for ours:

```run
curl -s -u learner:learner-devlab http://mon:3000/api/dashboards/uid/practice | jq '.dashboard | del(.id)' | head -n 20
```

`uid` is the part after `/d/` in the dashboard's address. `del(.id)` takes out a number that only means
something in this one database.

## Units

`94371840` and `90 MiB` are the same amount of memory; only one can be read in a hurry. The **unit** of a
panel does that: in JSON `"unit"` in `fieldConfig.defaults`, in the editor *Standard options → Unit*. Some
common ones:

| In JSON | In the editor | The query gives |
|---|---|---|
| `bytes` | bytes (IEC) | bytes |
| `s` | seconds (s) | seconds |
| `percent` | Percent (0-100) | 5 means 5 % |
| `percentunit` | Percent (0.0-1.0) | 0.05 means 5 % |

The unit doesn't change the number, only how it is written. The wrong one of the two percents is a classic
mistake: 5 % becomes 500 %.

## How slow are we?

Nine customers get their page in 10 ms, the tenth waits 5 seconds. The average is half a second, which is
true for nobody. A **percentile** is more honest. **p95** = 200 ms means: 95 % of the answers took 200 ms or
less, and 5 % took longer.

For that, programs count their answers in **buckets**: how many were faster than 0.1 s, than 0.2 s, and so on.
The label `le` ("less or equal") holds the limit. Prometheus measures its own pages this way:

```run
curl -s http://mon:9090/metrics | grep 'http_request_duration_seconds_bucket{handler="/metrics"' | head -n 5
```

`histogram_quantile` makes the percentile out of the buckets' rates:

```run
promtool query instant http://mon:9090 'histogram_quantile(0.95, sum by (le) (rate(prometheus_http_request_duration_seconds_bucket[5m])))'
```

`sum by (le)` adds up all pages but keeps the limits apart: without them there is nothing to calculate. The
result is an estimate, as exact as the buckets are fine.

```quiz
p95 is 2 seconds. What does that tell you?
- [x] One answer in twenty takes longer than 2 seconds
- [ ] The average answer takes 2 seconds
- [ ] 95 answers took 2 seconds
```

## What belongs on a dashboard

For a service, four questions are enough to begin with: how much **traffic** is there, how many **errors**,
how **slow** is it, and how **full** are its resources (memory, disk, connections)? They are called the four
*golden signals*. Add a panel only if you know what you would do when it changes.

Clean up the practice files:

```run
sudo rm -r /etc/grafana/practice /etc/grafana/provisioning/datasources/practice.yml /etc/grafana/provisioning/dashboards/practice.yml
```

## What you learned

| File | What it does |
|---|---|
| `/etc/grafana/provisioning/datasources/*.yml` | Where the numbers come from |
| `/etc/grafana/provisioning/dashboards/*.yml` | Which folder has dashboards (provider) |
| a folder of `*.json` | The dashboards themselves |

Now open **Practice**: the shop needs a dashboard that nobody can lose.
