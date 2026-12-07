A program started by hand in a terminal stops when the terminal closes, and nobody restarts it after
a crash or a reboot. On Linux, **systemd** does that job: it starts programs at boot, keeps them
running, and keeps their logs. A program run this way is called a **service**.

In this lesson you build a small practice service and watch systemd look after it. Press **Run it**
to try each command in the terminal on the right.

## Services and `systemctl`

`systemctl` is how you talk to systemd. `systemctl status NAME` shows how a service is doing.
`cron`, which runs scheduled jobs, is a service on every Ubuntu machine:

```run
systemctl status cron --no-pager
```

(`--no-pager` prints everything at once. Without it you may land in a scrollable view: the arrow
keys scroll, and **`q`** gets you out.) The lines that matter:

- `Loaded: … enabled`: it starts at **boot**
- `Active: active (running)`: it runs **now**
- `Main PID`: the process systemd watches
- at the bottom, the last lines of its **log**

```quiz
`systemctl status` says `enabled` and `inactive (dead)`. What does that mean?
- [x] It will start at the next boot, but isn't running now
- [ ] It's running now, but won't start at boot
- [ ] It's broken and can't be started
```

## The service file

Each service is described by a small text file, a **unit file**. Yours go in `/etc/systemd/system/`.
`systemctl cat` shows the file behind a service:

```run
systemctl cat cron --no-pager
```

A unit file has three sections:

```ini
[Unit]
Description=What this is, in words

[Service]
ExecStart=/full/path/to/program --its --options
User=the-user-it-runs-as
Restart=always

[Install]
WantedBy=multi-user.target
```

- `ExecStart`: the command to run. Use **full paths** (`/usr/bin/python3`, not `python3`).
  `which python3` tells you where a program lives.
- `User`: run as this user instead of `root`, which is safer.
- `Restart=always`: start it again whenever it stops or crashes.
- `WantedBy=multi-user.target`: "start me when the machine boots normally". `enable` needs this line.

```quiz
Which line makes systemd start a program again after it crashes?
- [x] `Restart=always`
- [ ] `WantedBy=multi-user.target`
- [ ] `User=web`
```

## Write a practice service

Our practice service runs `sleep infinity`, which waits forever and does nothing else, as the
system user `daemon` (an account for background programs; nobody logs in with it). Unit files belong to `root`, so we let `sudo tee` write the file (`tee`
writes what it receives into a file). `printf` builds the lines, with `\n` for each new line:

```run
printf '[Unit]\nDescription=Practice service\n\n[Service]\nExecStart=/usr/bin/sleep infinity\nUser=daemon\nRestart=always\n\n[Install]\nWantedBy=multi-user.target\n' | sudo tee /etc/systemd/system/practice.service
```

For your own services it's easier to type the file in an editor: `sudo nano /etc/systemd/system/NAME.service`,
save with **Ctrl+O** then **Enter**, leave with **Ctrl+X**.

After creating **or changing** a unit file, tell systemd to read it again:

```run
sudo systemctl daemon-reload
```

```quiz
You changed a unit file. What must you run before restarting the service?
- [x] `sudo systemctl daemon-reload`
- [ ] `sudo reboot`
- [ ] Nothing, systemd notices by itself
```

## Start it, and start it at boot

- `start` runs it **now**; `enable` makes it start **at boot**.
- `enable --now` does **both** at once.

```run
sudo systemctl enable --now practice
```

```run
systemctl status practice --no-pager
```

You should see `enabled` and `active (running)`, and `User=daemon` at work: the `sleep` belongs to
`daemon`:

```run
ps -o user,pid,cmd -C sleep
```

Other everyday commands: `sudo systemctl stop NAME`, `sudo systemctl restart NAME`,
`systemctl is-active NAME`, `systemctl is-enabled NAME`.

```quiz
What does `sudo systemctl enable --now web` do?
- [x] Starts `web` now and makes it start at every boot
- [ ] Only starts it now
- [ ] Only makes it start at the next boot
```

## Watch systemd restart it

Now crash the service on purpose: `kill -9` stops the process by force, as if it had crashed.
`systemctl show -p MainPID --value` prints just the PID systemd watches:

```run
sudo kill -9 $(systemctl show -p MainPID --value practice)
```

Wait a second, then look again: a **new** PID, still running. That's `Restart=always` at work.

```run
systemctl status practice --no-pager
```

The service's log tells the story. `journalctl -u NAME` shows the log of one service (`-n 10`: the
last 10 lines):

```run
journalctl -u practice -n 10 --no-pager
```

## Clean up

Stop the practice service and remove it, so only your real work remains:

```run
sudo systemctl disable --now practice
```

```run
sudo rm /etc/systemd/system/practice.service
```

```run
sudo systemctl daemon-reload
```

## You're ready

To test a web app, `curl localhost:PORT/path` fetches a page from the command line. Some apps
(Java ones especially) need 10–30 seconds to start, so be patient before you decide it's broken.


| Command | What it does |
|---|---|
| `sudo nano /etc/systemd/system/NAME.service` | Creates or edits a unit file |
| `sudo systemctl daemon-reload` | Makes systemd read changed unit files |
| `sudo systemctl enable --now NAME` | Starts now and at every boot |
| `systemctl status NAME` | Is it enabled? Is it running? Last log lines |
| `journalctl -u NAME -n 50 --no-pager` | The service's last 50 log lines |
| `sudo systemctl restart NAME` | Stops and starts it again |
| `curl localhost:PORT/path` | Asks a web app for a page |

Press **Go to practice**.
