This is a boss lab: no new commands, just a real outage and the tools you already know. This short
lesson is about **how** to look, so you don't guess at 3 am. The examples use services that have
nothing to do with the outage; try them in any of the three terminals.

Press **Run it** to try each command in the terminal on the right.

## A method

Guessing and changing things at random makes an outage worse. Instead:

1. **Follow the request.** Start where the visitor arrives (lb), then the next machine it talks to
   (web1), then the next (db). At each one ask: does it run, does it say why not, does it listen
   where the next one expects it?
2. **Change one thing at a time**, then look again. Fixing one problem often reveals the next.
3. **Write down** what you saw and did. That becomes the postmortem.

## Does it run?

`systemctl status` shows a service's state (`Active:`), its main process and its last log lines:

```run
systemctl status ssh --no-pager -n 3
```

`active (running)` is what you want. A service that crashes and is started again shows
`activating (auto-restart)` for a moment, and its main process number changes every time.

## What did it say?

The journal keeps everything a service printed, also from the runs that crashed:

```run
journalctl -u ssh -n 10 --no-pager
```

For a service that restarts in a loop, read from the **first** error after a start, not only the
last line: the last line is often just "Main process exited".

```quiz
A service starts again every 10 seconds. What do you do first?
- [x] Read `systemctl status` and its journal to see how each run ended
- [ ] Reinstall the program
- [ ] Restart the machine
> The cause is almost always written down; reinstalling or rebooting throws away the clues.
```

## Who listens where?

`ss -tlnp` lists the programs that wait for TCP connections. The `Local Address:Port` column tells
you where: `0.0.0.0` or `*` means every address of the machine, `127.0.0.1` or `[::1]` means this
machine only, so no other machine can connect.

```run
sudo ss -tlnp
```

## A service killed for its memory

systemd can cap how much memory a service may use (`MemoryMax=`). Above the cap, the kernel kills
it. Try it with a throwaway service that wants 100 MB under a 20 MB cap:

```run
sudo systemctl reset-failed hungry 2>/dev/null; sudo systemd-run --unit=hungry -p MemoryMax=20M python3 -c 'b = bytearray(100 * 1024 * 1024)'
```

```run
systemctl status hungry --no-pager -n 0
```

`failed (Result: oom-kill)`: **o**ut **o**f **m**emory, the kernel killed it (`signal=KILL`). The
kernel log says so too:

```run
sudo dmesg | grep -i 'killed process' | tail -n 2
```

```run
sudo systemctl reset-failed hungry
```

## Where a setting comes from

A unit's settings can be spread over the unit file and **drop-ins**, extra files in
`/etc/systemd/system/NAME.service.d/`. `systemctl cat` shows all of them, each under a line with
its file name:

```run
systemctl cat ssh.socket
```

After changing a unit or a drop-in, `sudo systemctl daemon-reload` makes systemd read them again,
and a restart of the service applies them.

## Asking a service directly

`curl -v` shows each step of a request. When nothing listens, it can't even connect:

```run
curl -sv -m 3 http://127.0.0.1:9/ 2>&1 | tail -n 3
```

A proxy such as nginx that can't reach the app behind it answers **502 Bad Gateway** (or **504
Gateway Timeout** when the app doesn't answer in time). So a 502 from lb says: nginx works, the
step after it doesn't.

```quiz
`curl http://lb/` answers `502 Bad Gateway`. Where is the problem?
- [x] Between nginx and the app it passes the request to
- [ ] nginx isn't running
- [ ] The visitor's browser
> If nginx weren't running, nobody would answer at all.
```

## The postmortem

Short is fine. For each problem: what you saw, how you found the cause, what you changed, and an
idea to stop it from happening again. Write it with `nano ~/postmortem.md` on lb when the shop is
back.
