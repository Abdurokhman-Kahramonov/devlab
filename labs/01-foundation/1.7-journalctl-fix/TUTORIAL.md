When a service won't start, guessing wastes time. The program almost always **says** what's wrong:
in its **logs**. In this lesson you learn to find and read a service's logs, and to spot the most
common kinds of errors.

Press **Run it** to try each command in the terminal on the right.

## Logs and the journal

Programs write messages about what they are doing: "started", "listening on port 8080", "could not
open file". Those messages are the **log**. For services, systemd collects them in the **journal**,
and `journalctl` reads it.

`journalctl -u NAME` (**u**nit) shows one service's log. The journal can be long, so ask for the end:

- `-n 50`: the last 50 lines
- `-e`: jump to the **e**nd (in the scrollable view; `q` quits)
- `--no-pager`: print everything at once

```run
journalctl -u ssh -n 20 --no-pager
```

```quiz
Which command shows the last 30 log lines of the service `web`?
- [x] `journalctl -u web -n 30 --no-pager`
- [ ] `systemctl cat web`
- [ ] `cat web.log`
```

## Time filters and following

`--since` limits the log to a time span, in plain words:

```run
journalctl -u ssh --since "1 hour ago" --no-pager
```

`-f` **f**ollows the log: new lines appear as they happen, which is great while you restart
something. It keeps running until you press **Ctrl+C**.

To search, pipe the log into `grep`. `grep -i` finds a word, ignoring capitals:

```run
journalctl -u ssh --no-pager | grep -i accepted
```

## A service that keeps failing

Let's build a broken practice service and investigate it like a real one. It tries to show a file
that doesn't exist, so it fails every time:

```run
printf '[Unit]\nDescription=Broken practice service\n\n[Service]\nExecStart=/usr/bin/cat /etc/does-not-exist.conf\nRestart=on-failure\nRestartSec=2\n' | sudo tee /etc/systemd/system/broken.service
```

```run
sudo systemctl daemon-reload
```

```run
sudo systemctl start broken
```

First look: `status`. Notice `activating (auto-restart)` or `failed`, and the exit code:

```run
systemctl status broken --no-pager
```

That's a **crash loop**: it starts, fails, systemd restarts it, it fails again. `status` shows only
the last few lines, so read the journal:

```run
journalctl -u broken -n 20 --no-pager
```

Find the line that explains it: `No such file or directory`. Good log reading means: find the
**first** error, and read the whole line.

```quiz
`systemctl status` shows a service starting, dying, and starting again. Where do you look first?
- [x] Its log: `journalctl -u NAME`
- [ ] Reinstall the program
- [ ] Reboot the machine
```

## Errors you will meet

A few messages come up again and again. Learn what they mean in plain words:

| The log says | It means |
|---|---|
| `No such file or directory` | A path in the config is wrong, or the file is missing |
| `Permission denied` | The service's user may not read or write that file |
| `Connection refused` | Nothing is listening at that address and port |
| `Address already in use` | Another program already uses that port |
| `Failed to locate executable` / `status=203/EXEC` | The program in `ExecStart` doesn't exist at that path |

To check what listens on a port, `ss -ltn` lists every **l**istening **T**CP port with **n**umbers:

```run
ss -ltn
```

Java programs (like most business apps) print long **stack traces**: dozens of lines starting with
`at …`. Don't read them top to bottom. Look for the first `ERROR` line and for lines starting with
`Caused by:`; the **last** `Caused by:` is usually the real reason.

```quiz
A service logs `Permission denied` when it opens `/var/lib/app/data.db`. What is most likely?
- [x] The user the service runs as may not access that file
- [ ] The file doesn't exist
- [ ] The disk is full
```

## Where the settings come from

`systemctl cat NAME` shows the unit file (and its path), so you can see **exactly** how the service
is started:

```run
systemctl cat broken --no-pager
```

Every line of a unit file can matter: `ExecStart` (what runs), `User` (as whom), and others such as
`Environment=` lines, which hand settings to the program (like `Environment=PORT=8080`). Compare
what the log complains about with what the unit file says.

To fix a service: edit the file (`sudo nano /etc/systemd/system/NAME.service`), then
`sudo systemctl daemon-reload` and `sudo systemctl restart NAME`, and read the log again.

## Clean up

Remove the practice service:

```run
sudo systemctl stop broken
```

```run
sudo rm /etc/systemd/system/broken.service
```

```run
sudo systemctl daemon-reload
```

## You're ready

| Command | What it does |
|---|---|
| `systemctl status NAME --no-pager` | Running? Failing? Last log lines |
| `journalctl -u NAME -n 50 --no-pager` | The last 50 log lines |
| `journalctl -u NAME --since "5 min ago"` | Only recent lines |
| `journalctl -u NAME -f` (Ctrl+C to stop) | Watch new lines live |
| `systemctl cat NAME` | The unit file and where it lives |
| `ss -ltn` | Which ports something listens on |
| `sudo systemctl daemon-reload && sudo systemctl restart NAME` | Apply an edited unit file |

Read first, change second, then read again. Press **Go to practice**.
