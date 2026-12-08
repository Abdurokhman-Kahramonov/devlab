Machines find each other by name. Small labs list the names in `/etc/hosts` on every machine,
but that gets old fast: one new server, and every copy of the file is out of date. A **DNS server**
keeps the list in one place and answers "which address has this name?" for everyone. In this lesson
you look at how Ubuntu resolves names, run a practice DNS server with **dnsmasq**, and point another
machine at it for one domain only.

This lab has two machines, `lb` and `web1`, each with its own terminal tab. **Run it** types into
the tab that is open, so check which tab you're on. Start on **lb**.

## Names and addresses

devlab writes the lab machines into `/etc/hosts`, between `# BEGIN devlab` and `# END devlab`:

```run
cat /etc/hosts
```

`getent hosts NAME` looks a name up the way programs do (first `/etc/hosts`, then DNS):

```run
getent hosts web1
```

`dig` asks a DNS server directly and shows its whole answer. `+short` keeps only the address:

```run
dig +short ubuntu.com
```

Without `+short` you see more. Look for `status:` near the top (`NOERROR` means it worked,
`NXDOMAIN` means "no such name") and the `SERVER:` line at the bottom, the server that answered:

```run
dig nope.invalid
```

```quiz
`dig` shows `status: NXDOMAIN`. What does that mean?
- [x] The DNS server says the name doesn't exist
- [ ] The DNS server is down
- [ ] The name exists but has no address
```

## Who answers on this machine

That `SERVER:` line said `127.0.0.53`. Programs on Ubuntu send their questions there, as
`/etc/resolv.conf` tells them:

```run
cat /etc/resolv.conf
```

On that address listens **systemd-resolved**, Ubuntu's own resolver. It passes questions on to the
network's DNS server and remembers the answers for a while (a **cache**). `resolvectl status` shows
which servers it uses:

```run
resolvectl status --no-pager
```

DNS uses port 53 (mostly UDP). See who holds it (`-u`: UDP, `-l`: listening, `-n`: numbers,
`-p`: process):

```run
sudo ss -lunp 'sport = :53'
```

`systemd-resolve` on `127.0.0.53:53` (and `127.0.0.54:53`). Keep that in mind.

```quiz
A program on lb looks up `ubuntu.com`. Where does the question go first?
- [x] To systemd-resolved on `127.0.0.53`, which asks the network's DNS server
- [ ] Straight to the internet's root DNS servers
- [ ] To `/etc/dnsmasq.conf`
```

## Install dnsmasq

**dnsmasq** is a small DNS server that is easy to set up: it answers from `/etc/hosts` and from its
own settings, and passes everything else on.

```run
sudo apt install -y dnsmasq
```

The install worked, but look at the service:

```run
systemctl status dnsmasq --no-pager
```

`failed`. Its log says why:

```run
journalctl -u dnsmasq -n 5 --no-pager
```

`Address already in use`. By default dnsmasq listens on port 53 of **every address at once** (the
**wildcard** address `0.0.0.0`). Linux refuses that while one address, `127.0.0.53`, already has
port 53 taken by systemd-resolved.

There are two ways out. You could switch systemd-resolved's listener off, but Ubuntu expects it
there: lb's own lookups would then go around it, and anything set up to ask `127.0.0.53` gets no
answer. That is fighting it. Or tell dnsmasq to listen on each of the machine's addresses **one by
one**: `bind-interfaces`. lb's own addresses are `127.0.0.1` and its network address; `127.0.0.53`
isn't one of them, so both programs fit. One catch: `bind-interfaces` takes only the addresses the
machine has when dnsmasq starts. Right after a boot the network address may come a moment later,
and dnsmasq would never listen on it. `bind-dynamic` works the same way and also picks up
addresses that appear later, so a service should use that one. (`listen-address=` picks the
addresses, together with one of these two; on its own it still opens the wildcard socket.)

```quiz
dnsmasq fails with "Address already in use" next to systemd-resolved. Which fix lets both run side by side?
- [x] Make dnsmasq listen on lb's addresses one by one (`bind-dynamic` or `bind-interfaces`)
- [ ] Stop systemd-resolved
- [ ] Reinstall dnsmasq
```

## A practice DNS server

Try the options on a second, practice dnsmasq: port 5300, its own small hosts file, the made-up
domain `practice.test`. First the hosts file:

```run
printf '10.0.0.5 cake\n10.0.0.6 tea\n' | sudo tee /etc/practice-hosts
```

Every `--option` here could also be a line `option` in a config file:

| Option | What it does |
|---|---|
| `--conf-file=/dev/null` | Ignore the normal config files (this is only practice) |
| `--port=5300` | Listen on port 5300 instead of 53 |
| `--bind-interfaces` | Listen on each address one by one, not on "every address" |
| `--no-hosts --addn-hosts=/etc/practice-hosts` | Read names from the practice file, not `/etc/hosts` |
| `--domain=practice.test --expand-hosts` | `cake` also answers as `cake.practice.test` |
| `--log-queries --log-facility=/var/log/practice-dns.log` | Write every question and what happened to it into a file |
| `--pid-file=/run/practice-dns.pid` | Note its process ID, so you can stop it later |

```run
sudo dnsmasq --conf-file=/dev/null --port=5300 --bind-interfaces --no-hosts --addn-hosts=/etc/practice-hosts --domain=practice.test --expand-hosts --log-queries --log-facility=/var/log/practice-dns.log --pid-file=/run/practice-dns.pid
```

Ask it (`@` picks the server, `-p` the port):

```run
dig +short @127.0.0.1 -p 5300 cake.practice.test
```

Now a name it doesn't know:

```run
dig @127.0.0.1 -p 5300 nothing.practice.test
```

Probably `NXDOMAIN`. But who said so? The log knows:

```run
sudo tail -n 5 /var/log/practice-dns.log
```

`forwarded nothing.practice.test to 127.0.0.53`: dnsmasq didn't know the name, so it asked its
**upstream** (the servers in `/etc/resolv.conf`), and that one asked the network's DNS server. For a
private domain that's wrong: your names leak to other servers, unknown names are slow, and a real
domain with that name could even answer. `--local=/practice.test/` says "this domain is mine:
answer it from what you know, never pass it on". Restart the practice server with it, and with an
**alias** (a **CNAME** record: a name that points to another name):

```run
sudo kill $(cat /run/practice-dns.pid)
```

```run
sudo dnsmasq --conf-file=/dev/null --port=5300 --bind-interfaces --no-hosts --addn-hosts=/etc/practice-hosts --domain=practice.test --expand-hosts --local=/practice.test/ --cname=cakes.practice.test,cake.practice.test --log-queries --log-facility=/var/log/practice-dns.log --pid-file=/run/practice-dns.pid
```

```run
dig @127.0.0.1 -p 5300 nothing.practice.test
```

```run
sudo tail -n 3 /var/log/practice-dns.log
```

`config nothing.practice.test is NXDOMAIN`: answered by dnsmasq itself. And the alias:

```run
dig +short @127.0.0.1 -p 5300 cakes.practice.test
```

The CNAME first, then the address it leads to. (The target of a `cname` must be a name dnsmasq
knows itself, from a hosts file for example.)

On Ubuntu the dnsmasq service reads `/etc/dnsmasq.conf` and every file in `/etc/dnsmasq.d/`,
with one option per line and without the `--` (`--local=/practice.test/` becomes
`local=/practice.test/`). It reads `/etc/hosts` when it starts, so after you change that file or
a config file: `sudo systemctl restart dnsmasq`.

One Ubuntu detail: the dnsmasq **service** doesn't take its upstream from `/etc/resolv.conf` but
from `/run/dnsmasq/resolv.conf`, a file nothing writes while systemd-resolved runs. So out of the
box it has no upstream and answers names it doesn't know with `REFUSED`. That's fine for a server
that only answers its own domain, but only `local=` makes it say `NXDOMAIN` for unknown names in
that domain. (`server=127.0.0.53` would give it an upstream.)

```quiz
A dnsmasq with an upstream server but without `local=/lab.internal/` gets a question for `nope.lab.internal`, a name it doesn't know. What does it do?
- [x] Passes the question on to its upstream DNS server
- [ ] Answers NXDOMAIN by itself
- [ ] Ignores the question
```

## Ask lb from web1, for one domain

Leave the practice server running and switch to the **web1** tab.

systemd-resolved can send questions for one domain to a different server. Its settings go in a
drop-in: a file in `/etc/systemd/resolved.conf.d/` with a `[Resolve]` section:

| Setting | What it does |
|---|---|
| `DNS=ADDRESS` | A DNS server to use (an address, optionally `:PORT`; not a name) |
| `Domains=~practice.test` | The `~` makes it a **routing domain**: questions for names under `practice.test` go only to this server |

It needs lb's address, not its name (resolved can't look up the name of its own DNS server):

```run
getent hosts lb
```

```run
sudo mkdir -p /etc/systemd/resolved.conf.d
```

`$(getent hosts lb | awk '{print $1}')` puts lb's address into the file:

```run
printf '[Resolve]\nDNS=%s:5300\nDomains=~practice.test\n' "$(getent hosts lb | awk '{print $1}')" | sudo tee /etc/systemd/resolved.conf.d/practice.conf
```

```run
sudo systemctl restart systemd-resolved
```

```run
resolvectl status --no-pager
```

Under `Global` you see the new server and `DNS Domain: ~practice.test`. Now web1 knows the practice
names, for every program:

```run
resolvectl query cake.practice.test
```

```run
getent hosts cakes.practice.test
```

Questions for names under `practice.test` go to lb and nowhere else. One detail: a server in the
`[Resolve]` section is a **global** one, so systemd-resolved also asks it about other names, next to
the network's own server, and uses the first good answer. lb's dnsmasq passes those on, so they keep
working. And because lb's address is written into the file, the file must be updated if lb ever
gets a new address.

```quiz
web1 has a resolved drop-in with `DNS=` lb's address and `Domains=~corp.example`. Who answers a question for `wiki.corp.example`?
- [x] Only lb
- [ ] Only web1's usual DNS server
- [ ] Nobody, until web1's `/etc/hosts` lists the name
> A routing domain (with ~) sends every name under it to the servers it belongs to, and only there.
```

## Clean up

On **web1**, remove the practice drop-in:

```run
sudo rm /etc/systemd/resolved.conf.d/practice.conf
```

```run
sudo systemctl restart systemd-resolved
```

Switch to the **lb** tab and stop the practice server:

```run
sudo kill $(cat /run/practice-dns.pid)
```

```run
sudo rm /etc/practice-hosts /var/log/practice-dns.log
```

## You're ready

| Command | What it does |
|---|---|
| `dig @SERVER NAME` | Asks one DNS server directly (`+short`: the answer only) |
| `getent hosts NAME` | Looks a name up the way programs do |
| `sudo ss -lunp 'sport = :53'` | Who listens on the DNS port |
| `journalctl -u dnsmasq` | Why dnsmasq didn't start |
| `domain=` + `expand-hosts` | Names from `/etc/hosts` also answer with the domain |
| `local=/DOMAIN/` | Answer this domain locally, never pass it on |
| `cname=ALIAS,TARGET` | An alias |
| `bind-dynamic` | Listen on each address one by one, also on addresses that appear later |
| `resolvectl status` / `resolvectl query NAME` | What systemd-resolved uses, and a test lookup |

Press **Go to practice**.
