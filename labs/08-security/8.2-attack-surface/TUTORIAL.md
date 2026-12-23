Attack only your own lab machines. Scanning someone else's system without permission is a crime
in most countries.

A server's **attack surface** is everything a stranger can talk to. In this lesson you list the
open ports of a machine from the inside, knock on them from the outside with **nmap**, follow a port
to the service behind it, see the difference between "listens on every address" and "listens on
localhost", and set up **fail2ban**, which blocks addresses that keep failing to log in.

This lab has two machines, `lb` and `web1`, each with its own terminal tab. **Run it** types into
the tab that is open, so check which tab you're on.

## The inside view

On **web1**, `ss` lists the ports programs listen on: `-l` listening, `-t` TCP, `-n` numbers instead
of names, `-p` the program (that needs `sudo`):

```run
sudo ss -ltnp
```

The **Local Address** column says where each one listens:

| Address | What it does |
|---|---|
| `127.0.0.1:PORT`, `[::1]:PORT` | localhost only: only programs on this machine can connect |
| `0.0.0.0:PORT`, `[::]:PORT`, `*:PORT` | every address of the machine: anyone who can reach it over the network |
| `10.1.2.3:PORT` | that one address only |

`127.0.0.53` is the machine's own DNS helper, also local. Everything that listens on every address
is part of the attack surface.

```quiz
`ss` shows `127.0.0.1:6000` and `0.0.0.0:7000`. Which one can lb reach?
- [x] Only 7000
- [ ] Only 6000
- [ ] Both
> 127.0.0.1 is reachable only from the machine itself.
```

## The outside view: nmap

The inside view needs a login on the machine. An attacker only has the outside view: they knock on
every port and see which ones answer. That is what **nmap** does. On **lb**, try three ports of web1.
After a restart of a machine or of your computer, click **Start machines** before you scan: until
then `web1` can lead to a machine that isn't yours.

```run
nmap -Pn -p 22,80,8080 web1
```

`-Pn` skips nmap's "is the host up?" test and scans anyway. Each port comes back as one of:

| State | What it does |
|---|---|
| `open` | a program accepted the connection |
| `closed` | the machine answered "nothing here" |
| `filtered` | no answer at all: a firewall dropped the knock |

`-sV` goes further: it talks to each open port and guesses the program and its version from the
answer:

```run
nmap -Pn -sV -p 22,8080 web1
```

Without `-p`, nmap tries only the 1000 most common ports; `-p-` means all 65535. Programs that
were started "just for a test" rarely use common ports. When `-sV` says `unknown`, ask the port
yourself, for example with `curl http://web1:PORT/`: error pages often name the server.

```quiz
nmap reports a port as `filtered`. What do you know?
- [x] Something dropped the knock, so you can't tell from here whether a program listens
- [ ] No program listens on it
- [ ] A program listens on it and is safe
> Only `open` proves a listener. `filtered` means a firewall, which hides the port but doesn't close it at the source.
```

## From a port to its service

`ss -p` names the program and its process number (PID). systemd tells which service a PID belongs
to: `systemctl status` takes a PID too. On **web1**, for port 8080:

```run
systemctl status "$(sudo ss -ltnpH 'sport = :8080' | grep -o 'pid=[0-9]*' | head -n 1 | cut -d= -f2)" --no-pager | head -n 4
```

The first line is the service, `Loaded:` its unit file and whether it starts at boot (`enabled`).
`systemctl cat SERVICE` shows the whole unit: what it runs, as whom, with which settings.

## Closing a door at the source

Two good ways:
- The program isn't needed: `sudo systemctl disable --now SERVICE` stops it and keeps it from
  starting at boot. If the program came as a package nobody needs, removing the package is even
  better.
- The program is needed, but only on this machine: make it listen on `127.0.0.1`. Every program
  has its own setting for that, for example:

| Program | Setting for localhost only |
|---|---|
| nginx | `listen 127.0.0.1:80;` |
| PostgreSQL | `listen_addresses = 'localhost'` |
| Redis | `bind 127.0.0.1 -::1` in `/etc/redis/redis.conf` |
| Spring Boot | `server.address=127.0.0.1` (or the variable `SERVER_ADDRESS`) |
| Java debug agent | `-agentlib:jdwp=...,address=127.0.0.1:PORT` (`*:PORT` means every address) |
| `python3 -m http.server` | `--bind 127.0.0.1` |

Then restart the service and look with `ss` again.

```quiz
Why not just block the leftover ports with a firewall?
- [x] The program still runs and listens: a firewall mistake, or someone on the machine, can still reach it
- [ ] Firewalls can't block TCP ports
- [ ] nmap ignores firewalls
> Defence in depth: close the door at the source first; a firewall is the second wall.
```

## Try it: a door you open yourself

On **web1**, start a small web server for 60 seconds (`timeout 60`) in the background, and see where
it listens:

```run
(timeout 60 python3 -m http.server 8765 --directory /tmp >/dev/null 2>&1 &) ; sleep 1; ss -ltn 'sport = :8765'
```

Every address. On **lb**, knock:

```run
curl -s -o /dev/null -w 'HTTP %{http_code}\n' -m 3 http://web1:8765/
```

`HTTP 200`: lb can read web1's `/tmp`. Now on **web1**, stop it and start it again on localhost
only:

```run
pkill -f 'http.server 8765'; (timeout 60 python3 -m http.server 8765 --bind 127.0.0.1 --directory /tmp >/dev/null 2>&1 &) ; sleep 1; ss -ltn 'sport = :8765'
```

On **lb**, the same knock now gets no answer (`HTTP 000`):

```run
curl -s -o /dev/null -w 'HTTP %{http_code}\n' -m 3 http://web1:8765/
```

## fail2ban

SSH on web1 is open to the world, and bots try passwords on every open port 22 on the internet.
**fail2ban** reads the log of failed logins and, when one address fails too often, adds a firewall
rule that blocks it for a while. Each service it watches is a **jail**. On **web1**:

```run
sudo apt install -y fail2ban
```

Ubuntu switches on the `sshd` jail at once. Its status shows how many failed logins it has seen and
which addresses it has banned:

```run
sudo fail2ban-client status sshd
```

fail2ban also reads the failed logins that are already in the journal. If someone (or an earlier
Check of this lab) failed from lb in the last minutes, fail2ban may ban lb as soon as it starts.

Two settings decide when it bans, one how long, and one who is never banned:

| Setting | What it does |
|---|---|
| `maxretry` | how many failed logins it takes |
| `findtime` | ...within this time (`10m`, `1h`) |
| `bantime` | how long the ban lasts (`-1` = for ever) |
| `ignoreip` | addresses and networks that are never banned, separated by spaces |

Ask the running jail for its current values (in seconds):

```run
for s in maxretry findtime bantime; do echo "$s: $(sudo fail2ban-client get sshd $s)"; done
```

The defaults live in `/etc/fail2ban/jail.conf`, which an update may overwrite. Your own settings go
into a file in `/etc/fail2ban/jail.d/` ending in `.local` or `.conf`, under a `[sshd]` heading;
fail2ban reads them after `jail.conf`, so their values win. Ubuntu's own file is already there:

```run
ls /etc/fail2ban/jail.d/ && cat /etc/fail2ban/jail.d/defaults-debian.conf
```

After a change: `sudo systemctl restart fail2ban`.

## Don't ban yourself

Your terminal and devlab reach web1 over SSH from your own computer. If fail2ban ever banned that
address, you would be locked out. SSH puts the address a session comes from into `$SSH_CLIENT`
(address, its port, and this machine's port):

```run
echo "$SSH_CLIENT"
```

The first word is the address to put into `ignoreip`. Keep `127.0.0.1/8 ::1` there too.

```quiz
Why not put the whole network, like `10.0.0.0/8`, into `ignoreip`?
- [x] Every machine in that network could then try passwords for ever, an attacker's too
- [ ] fail2ban only accepts single addresses
- [ ] It would ban your own address
> Ignore only what you must: your own address.
```

To lift a ban by hand: `sudo fail2ban-client set sshd unbanip ADDRESS`.
`sudo fail2ban-client get sshd banip --with-time` lists the bans with their start, length and end.

| Command | What it does |
|---|---|
| `sudo ss -ltnp` | ports that programs listen on, with the program |
| `nmap -Pn -p- HOST` | knock on all 65535 TCP ports |
| `nmap -Pn -sV -p PORTS HOST` | guess the program and version behind open ports |
| `systemctl status PID` | the service a process belongs to |
| `sudo systemctl disable --now SERVICE` | stop it, and not at boot either |
| `sudo fail2ban-client status sshd` | failed logins and bans of the sshd jail |
| `sudo fail2ban-client get sshd SETTING` | the running value of a setting |
| `sudo fail2ban-client set sshd unbanip ADDRESS` | lift a ban |
