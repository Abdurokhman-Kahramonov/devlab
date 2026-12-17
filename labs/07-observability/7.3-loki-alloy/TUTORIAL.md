With one server you can log in and read its logs. With ten, you can't: which one had the request? So
companies send all logs to **one place** and ask their questions there. In this lesson you send the small
log of a tea bar to **Loki** with **Alloy**, ask questions in Loki's language **LogQL**, and learn the one
rule that everybody breaks once: what may be a *label*. The shop stays untouched.

Press **Run it** to try each command in the terminal.

## Two programs, two jobs

| Program | What it does |
|---|---|
| **Loki** | Stores log lines and answers questions. One for the whole company |
| **Alloy** | Reads logs where they are written and sends them to Loki. One on every server |

(In older articles the second one is called *Promtail*. Alloy took its place.)

Ask Loki whether it is ready:

```run
curl -s http://127.0.0.1:3100/ready
```

```quiz
Ten servers, one Loki. How many Alloys?
- [x] Ten, one on each server
- [ ] One, next to Loki
- [ ] None, Loki reads the files of all servers
> Alloy reads local files and the local journal, so it has to be where they are.
```

## What Alloy is told

Alloy's configuration describes a pipe made of parts. This one ships `~/practice/tea.log`:

```run
cat ~/practice/tea.alloy
```

Read it from top to bottom. Every part has a **kind** (`loki.source.file`), a **name** that you choose
(`"tea"`), and settings. `forward_to` says which part gets the lines next:

`file_match` → `source.file` → `process` → `write` → Loki

Check the file before you use it. No output means that all is well:

```run
alloy validate ~/practice/tea.alloy
```

On this VM, Alloy runs as a service with `/etc/alloy/config.alloy`. For practice, start a second one with
the tea bar's file, as a service named `tea-alloy`:

```run
sudo systemd-run --unit tea-alloy alloy run --disable-reporting --server.http.listen-addr=127.0.0.1:12346 --storage.path=/tmp/tea-alloy ~/practice/tea.alloy
```

It has sent everything after a few seconds. Did something go wrong? Its own log would say so:

```run
sleep 8; journalctl -u tea-alloy -n 5 --no-pager
```

## Ask Loki

`logcli` asks Loki from the terminal. A question starts with **labels** in curly brackets: they pick a
**stream** of lines.

```run
logcli query --quiet --limit 5 '{app="tea"}'
```

You see the time, the labels and the line. `-o raw` shows only the line:

```run
logcli query --quiet --limit 3 -o raw '{app="tea"}'
```

After the labels come filters. `|=` keeps lines that contain a text:

```run
logcli query --quiet -o raw '{app="tea"} |= "e51b"'
```

The newest line comes first, so read the story of a request from the bottom up.

`| json` takes the line apart. After it, you can use every field of the line:

```run
logcli query --quiet -o raw '{app="tea"} | json | status >= 500'
```

Without `--since`, `logcli` looks at the last hour only.

```quiz
Which query finds the tea bar's lines with status 404?
- [x] `{app="tea"} | json | status=404`
- [ ] `{app="tea", status="404"}`
- [ ] `status=404`
> status is a field inside the line, not a label. And every query starts with labels.
```

## Labels: few, and boring

Which labels exist?

```run
logcli labels --quiet
```

`app` and `level` come from the configuration. (Loki and Alloy add a few by themselves, such as `filename`
and `service_name`.) And which values does one have?

```run
logcli labels --quiet level
```

Loki doesn't look into your lines when it stores them. It only sorts them by their labels, one **stream**
per combination, and that makes it fast and cheap. So the rule: **a label has a handful of values, known
in advance**: the app, the level, the server.

Now imagine the request id as a label. Every request has a new one, so every request makes a new stream:
millions of tiny ones. Loki gets slow and then refuses. And you don't need it: `|= "e51b"` and `| json`
find the line anyway.

```quiz
What is a good label?
- [x] The name of the server
- [ ] The request id
- [ ] The customer's e-mail address
> A few servers: a few streams. Ids and addresses never end (and an address is nobody's business).
```

## Count with LogQL

`count_over_time(… [1h])` counts the lines of the last hour, for each stream:

```run
logcli instant-query --quiet 'count_over_time({app="tea"}[1h])'
```

`sum by (…)` adds up what belongs together. By level:

```run
logcli instant-query --quiet 'sum by (level) (count_over_time({app="tea"}[1h]))'
```

The same works with fields from inside the line, if `| json` comes first. Requests per status:

```run
logcli instant-query --quiet 'sum by (status) (count_over_time({app="tea"} | json | status > 0 [1h]))'
```

Read it from the inside out: the lines, the count, the sum.

## The journal

Not every log is a file. For services, Alloy has the part `loki.source.journal`. It reads the journal and
picks the lines that fit `matches`. For the SSH service it would look like this:

```
loki.source.journal "ssh" {
  matches    = "_SYSTEMD_UNIT=ssh.service"
  labels     = { app = "ssh" }
  forward_to = [loki.write.local.receiver]
}
```

Without `matches`, it sends the **whole** journal, including things that don't belong in front of everybody.

The service `alloy` may read the journal because its user is in the group `systemd-journal`, and nginx's
files because of the group `adm`:

```run
id alloy
```

## Restart without losing anything

Alloy writes down how far it has read, in its storage folder. After a restart it goes on from there, so
no line is missing and none comes twice. Stop the practice one:

```run
sudo systemctl stop tea-alloy
```

A running Alloy takes a new configuration with `systemctl reload`. If the new file is broken, it keeps the
old one and complains in its log, so always `alloy validate` first.

```quiz
You changed the file, reloaded, and nothing is different. Where do you look?
- [x] `alloy validate FILE` and `journalctl -u alloy`
- [ ] In Loki's data folder
- [ ] In the shop's log
```

## What you learned

| Command | What it does |
|---|---|
| `alloy validate FILE` | Is the configuration all right? |
| `logcli labels` | Which labels exist |
| `logcli query '{app="tea"} \|= "text"'` | Lines that contain a text |
| `logcli query '{app="tea"} \| json \| status=404'` | Lines by a field inside them |
| `logcli instant-query 'sum by (level) (count_over_time({…}[5m]))'` | Count lines in groups |

Now open **Practice**: the shop and nginx write to two places, and Loki is still empty.
