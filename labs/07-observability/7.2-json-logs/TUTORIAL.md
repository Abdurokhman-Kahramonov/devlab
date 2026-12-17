A busy app writes thousands of log lines, and the lines of different customers are mixed. To find out
what happened to **one** customer, two things help: logs that a program can read (**JSON**), and an **id**
on every line that belongs to one request. In this lesson you learn both with the small log of a tea bar,
`~/practice/tea.log`, and the tool **`jq`**. The shop stays untouched.

Press **Run it** to try each command in the terminal.

## Text or JSON?

A log line for people looks like this:

```
08:00:32 ERROR brewing tea took 1004 ms, status 500
```

Easy to read, hard to count. Where does the number start? Is `500` a status or a price? In a **JSON** log,
every value has a name:

```run
head -n 3 ~/practice/tea.log
```

Each line is one complete object, from `{` to `}`. A program can pick out `status` without guessing, and
new fields don't break anything.

`jq` reads JSON. Alone, with `.`, it prints it nicely:

```run
head -n 1 ~/practice/tea.log | jq .
```

```quiz
Why do companies log JSON, although people find it harder to read?
- [x] Programs can search, filter and count it without guessing
- [ ] It takes less space on the disk
- [ ] It is encrypted
```

## Pick fields

A dot and a name give one field:

```run
jq .path ~/practice/tea.log | head -n 4
```

`null` means that this line has no such field. `-r` (**r**aw) leaves the quotes out, and a comma gives
several fields:

```run
jq -r '.level, .message' ~/practice/tea.log | head -n 4
```

`\(…)` inside a text builds a line of your own:

```run
jq -r '"\(.time) \(.level) \(.message)"' ~/practice/tea.log | head -n 8
```

Put the whole expression in **single** quotes, so that bash leaves the `$`, the `"` and the spaces alone.

## Pick lines

`select(…)` keeps only the lines for which the condition is true. `-c` (**c**ompact) prints one line per
object:

```run
jq -c 'select(.status == 500)' ~/practice/tea.log
```

Other comparisons work too, and `and` connects them. Numbers have no quotes, texts do:

```run
jq -c 'select(.status >= 400 and .method == "GET")' ~/practice/tea.log
```

`startswith` is handy for times. These are the lines of one minute:

```run
jq -c 'select(.time | startswith("2026-12-01T08:01"))' ~/practice/tea.log
```

The `Z` at the end of a time means **UTC**, the world's common clock. Servers log in UTC so that logs from
different countries fit together. Your own clock may show another hour.

```quiz
Which command shows the failed orders (POST, status 500)?
- [x] `jq -c 'select(.method == "POST" and .status == 500)' tea.log`
- [ ] `jq -c 'select(.method == POST and .status == "500")' tea.log`
- [ ] `jq -c '.method == "POST", .status == 500' tea.log`
> Texts in quotes, numbers without. A condition without select prints true or false.
```

## Follow one request

Somebody waited a second for tea and got an error. The line says *that* it failed, not *why*:

```run
jq -c 'select(.path == "/brew")' ~/practice/tea.log | head -n 1
```

Look at its `requestId`: `e51b`. The program writes the same id on **every** line that belongs to this
request. So ask for the id:

```run
jq -r 'select(.requestId == "e51b") | "\(.level) \(.message)"' ~/practice/tea.log
```

There is the reason, one line before the error: no cups. In a busy shop, hundreds of other lines would be
in between. The id finds them all the same.

It gets better when several programs share the id. The first one (often nginx) makes it up and sends it
along in a **header**, usually `X-Request-Id`; the next one writes it into its own log. One id then leads
through all the logs.

```quiz
An app logs "connection lost" 40 times a minute. How do you know which one hit your customer?
- [x] By the request id: it is on that line and on the customer's request line
- [ ] By the order of the lines: the line above always belongs to it
- [ ] By the level: the customer's line is an ERROR
```

## Count

How many requests for each path failed? Print only the paths, `sort` them so that equal ones stand
together, and let `uniq -c` count:

```run
jq -r 'select(.status >= 400) | .path' ~/practice/tea.log | sort | uniq -c
```

Without `select` you count all requests:

```run
jq -r 'select(.status) | "\(.status) \(.path)"' ~/practice/tea.log | sort | uniq -c
```

## JSON in the journal

A service writes to the journal, and `journalctl` puts the time and the name in front of each line. `-o cat`
leaves that out:

```run
journalctl -u nginx -o cat -n 3 --no-pager
```

These lines come from systemd ("Started…"), and they are text. `jq` stops at the first line that isn't
JSON:

```run
(echo "Started tea bar"; tail -n 1 ~/practice/tea.log) | jq .status
```

So let `grep` pass only the lines that start with a `{`:

```run
(echo "Started tea bar"; tail -n 1 ~/practice/tea.log) | grep '^{' | jq .status
```

```quiz
`journalctl -u app -o cat | jq .status` ends with "parse error". What is the likely reason?
- [x] Some lines are not JSON, for example systemd's own
- [ ] jq can't read from a pipe
- [ ] The journal is encrypted
```

## What you learned

| Command | What it does |
|---|---|
| `jq -r .path FILE` | One field of each line, without quotes |
| `jq -c 'select(.status == 500)' FILE` | Only the lines that fit |
| `jq -r '… \| .path' FILE \| sort \| uniq -c` | Count equal values |
| `journalctl -u NAME -o cat` | A service's lines without time and name |
| `grep '^{'` | Only lines that start like JSON |

Now open **Practice**: the phone is ringing, and the shop's logs can't answer yet.
