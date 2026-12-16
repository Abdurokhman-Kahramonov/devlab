When a program breaks at night, its **log** is the only witness. The first question is always the same:
*where did it write?* That depends on how the program runs. In this lesson you read the log of a
service, a container and a pod, see what happens to a log when its program starts again, and keep logs
from filling the disk. You practise with things named `talker`, so the real task stays untouched.

Press **Run it** to try each command in the terminal.

## Programs write, somebody else keeps

A modern program doesn't care about log files. It writes lines to its output, just like `echo` does,
and whoever started it keeps them:

| Started by | Keeps the lines in | Read them with |
|---|---|---|
| systemd | the **journal** | `journalctl` |
| Docker | one file per container | `docker logs` |
| Kubernetes | files on the node | `kubectl logs` |

So the command depends on who started the program, not on the program itself.

```quiz
A Java app runs in a Docker container. Where do you look first?
- [x] `docker logs`, because Docker started it
- [ ] `journalctl`, because Java is a service
- [ ] In the app's folder, because every app writes a file there
> Who started it keeps its lines.
```

## The journal: services

`systemd-run` starts a command as a small service. This one writes two lines and then fails:

```run
sudo systemd-run --unit talker sh -c 'echo "talker starts"; echo "ERROR: no tea left" >&2; exit 3'
```

What does systemd think of it?

```run
systemctl status talker --no-pager
```

The status shows the result (`code=exited, status=3`) and the last few lines. For the whole story, ask
the journal. `-u` picks the service, `-n` says how many lines from the end:

```run
journalctl -u talker -n 20 --no-pager
```

The last lines come from systemd itself: "Failed with result…". That is *what* happened. *Why* is
further up, in the program's own words.

A failed service stays in systemd's list until you clear it:

```run
sudo systemctl reset-failed talker
```

```quiz
The last line in the journal is "Failed with result 'exit-code'". What now?
- [x] Read further up: the program's own lines come before it
- [ ] Nothing more to find; the reason is "exit-code"
- [ ] Start the service again and hope
> systemd only knows that the program ended with an error. The program knows why.
```

## Docker: containers

A container that talks, complains and stops:

```run
docker run -d --name talker alpine:3.25 sh -c 'for i in $(seq 300); do echo "cup $i"; done; echo "ERROR: the pot is empty" >&2; exit 4'
```

`docker ps` shows only what runs. `-a` (**a**ll) shows stopped containers too, with their exit code:

```run
docker ps -a --filter name=talker
```

A stopped container still has its log. `--tail` shows the end of it:

```run
docker logs --tail 3 talker
```

In a long log, `grep` finds the line. But look at what happens here:

```run
docker logs talker | grep -c cup
```

You asked only for a number, and the error line is on your screen as well! A program has **two**
outputs: *stdout* for normal lines and *stderr* for complaints. The pipe `|` carries only stdout;
stderr goes past it, straight to the screen. `2>&1` puts stderr into stdout, so `grep` sees everything:

```run
docker logs talker 2>&1 | grep -i error
```

```quiz
`docker logs app | grep -i error | wc -l` says 0, but you see an error on the screen. Why?
- [x] The error came on stderr, and the pipe only carries stdout; add `2>&1`
- [ ] grep can't read Docker's logs
- [ ] The container was already stopped
```

## A new container, a new log

Remove the container, and its log is gone with it:

```run
docker rm talker
```

```run
docker logs talker
```

So: **read first, then remove.** (`docker restart` keeps the log, but an update doesn't: a new version means a
new container.) That is why companies copy their logs to a central place. You build one in lab 7.3.

## Kubernetes: pods

Kubernetes starts a broken container again by itself. This pod breaks after 5 seconds, but works the second
time:

```run
kubectl apply -f ~/practice/talker.yaml
```

Give it half a minute, and look at the columns `STATUS` and `RESTARTS`:

```run
sleep 30; kubectl get pods talker
```

It runs, and all seems well. But why did it restart? `kubectl logs` shows the container that runs **now**, and
that one knows nothing about it:

```run
kubectl logs talker
```

`--previous` shows the container **before** the last restart, the one that broke:

```run
kubectl logs talker --previous
```

Kubernetes keeps only one previous container. After two restarts, the first reason is gone.

A pod that breaks again and again has to **wait** before each new start, longer every time: 10 seconds, 20, 40, up
to 5 minutes. Its `STATUS` is then `Error` or `CrashLoopBackOff`. During that pause nothing runs, and the
container that broke is still the last one. So:

| `STATUS` | The reason is in |
|---|---|
| `Running` | `kubectl logs POD --previous` |
| `Error`, `CrashLoopBackOff` | `kubectl logs POD` |

With the wrong one you get a log without the reason, or the message `unable to retrieve container logs`.
Then try the other one.

```quiz
A pod has restarted once and works again. Which log says why?
- [x] `kubectl logs POD --previous`
- [ ] `kubectl logs POD`
- [ ] None, Kubernetes throws it away at once
> The old container's log stays until the next restart.
```

Clean up:

```run
kubectl delete pod talker --now
```

## How much disk do they take?

Logs grow day and night. The journal knows its own size:

```run
journalctl --disk-usage
```

By itself it stops at a tenth of the disk (4 GB at most), and then deletes its oldest lines. On a small disk that is
often still too much. The setting is in `journald.conf`; a `#` in front means "this is the default":

```run
grep -i MaxUse /etc/systemd/journald.conf
```

`SystemMaxUse=` is for the journal on the disk. Like most services, `systemd-journald` reads its
settings when it starts, so a change needs a restart of that service.

Docker's way to keep logs has **no limit at all**. A container that talks a lot fills the disk, and
then everything on the machine stops. Two options change that: how big one file may get, and how many
files to keep:

```run
docker run -d --name talker --log-opt max-size=1m --log-opt max-file=2 alpine:3.25 sh -c 'echo hello'
```

```run
docker inspect -f '{{json .HostConfig.LogConfig}}' talker
```

This container keeps at most 2 files of 1 MB. Nobody remembers to type that every time, so the same
options can be the default for all new containers, in Docker's own settings file
`/etc/docker/daemon.json`:

```json
{
  "log-opts": { "max-size": "1m", "max-file": "2" }
}
```

It is JSON: numbers are in quotes here, and one missing comma keeps Docker from starting. So check the
file **before** you restart Docker. This command only reads it:

```run
sudo dockerd --validate
```

Containers that exist already keep the settings they were made with.

```run
docker rm talker
```

```quiz
`max-size` is 20m and `max-file` is 5. How much disk can the logs of 3 containers take?
- [x] 300 MB: 3 × 5 × 20
- [ ] 20 MB
- [ ] 100 MB
> The limit is per container.
```

## What you learned

| Command | What it does |
|---|---|
| `journalctl -u NAME -n 50 --no-pager` | The last 50 lines of a service |
| `docker ps -a` | All containers, stopped ones too |
| `docker logs NAME 2>&1` | All lines of a container, errors included |
| `kubectl logs POD --previous` | The log of the container before the restart |
| `journalctl --disk-usage` | How much disk the journal takes |
| `sudo dockerd --validate` | Is Docker's settings file all right? |

Now open **Practice**: three programs had a bad night, and nobody has looked yet.
