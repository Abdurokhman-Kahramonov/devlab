Attack only your own lab machines. Trying the same against someone else's system without
permission is a crime in most countries.

When a provider gives you no private network, you build one. In this lesson you look at what a
stranger on the same network can reach, learn how **WireGuard** keys and its configuration work,
find out where PostgreSQL listens and when it starts at boot, write firewall rules for one network
card, and watch the database traffic on the wire.

This lab has three machines, `db`, `web1` and `lb`, each with its own terminal tab. **Run it**
types into the tab that is open, so check which tab you're on. Nothing in this lesson changes the
tunnel, PostgreSQL or the firewall: you practise with files in your home folder.

## What a stranger can reach

`lb` plays another customer's machine on the provider's network. On **lb**, try to open a
connection to PostgreSQL's port on db. Bash can open one with `/dev/tcp/HOST/PORT`, and
`timeout 3` gives up after 3 seconds:

```run
timeout 3 bash -c 'exec 3<>/dev/tcp/db/5432' && echo "db:5432 answers lb" || echo "db:5432 doesn't answer lb"
```

It answers: anyone on this network can try passwords against your database. On **web1**, look at
the shop's own connections to port 5432 (`-t` TCP, `-n` numbers, `-p` the program):

```run
sudo ss -tnp '( dport = :5432 )'
```

They go to db's address on the shared network. PostgreSQL encrypts them (TLS), but with a
self-signed certificate that the shop doesn't check. So the shop would talk just as happily to a
machine that only pretends to be db.

```quiz
The connection between the shop and PostgreSQL is encrypted with a certificate nobody checks. Is that enough on a shared network?
- [x] No: an attacker in the middle can pretend to be db, and port 5432 is still open to everyone
- [ ] Yes: encrypted traffic can't be read by anyone
- [ ] Yes, as long as the password is long
> Encryption without checking who answers stops someone who only listens, not someone who answers in db's place.
```

## Keys: one pair per machine

WireGuard connects two machines over UDP. Each machine has a **private key**, which never leaves
it, and a **public key**, made from the private one, which you give to the other side. A machine
lets a packet into the tunnel only if it was made with the private key that belongs to a public key
it knows. The tools are in the package cache. On **db**:

```run
sudo apt install -y wireguard-tools
```

`wg genkey` prints a new private key; `wg pubkey` reads a private key and prints its public key.
Try it with a practice key in your home folder:

```run
wg genkey > ~/practice.key && wg pubkey < ~/practice.key
```

Look at who may read the file:

```run
ls -l ~/practice.key
```

`wg genkey` already warned about a "world accessible file": the `r` in the last group of the rights
means every user on the machine can read it. For a real key that is a leak. The **umask**
decides the rights of new files; `umask 077` means "nothing for group and others". In brackets it
only applies to that one command:

```run
(umask 077 && wg genkey > ~/practice2.key) && ls -l ~/practice2.key
```

`-rw-------`: only the owner. A real private key belongs to root, in `/etc/wireguard/`, a folder
only root may open:

```run
sudo ls -ld /etc/wireguard
```

```quiz
web1 needs to know something about db's key. What do you copy to web1?
- [x] db's public key
- [ ] db's private key
- [ ] Both keys
> Each machine makes its own pair. Only public keys travel; a private key that was copied is no longer private.
```

## The configuration file

`wg-quick` reads `/etc/wireguard/NAME.conf` and makes an interface with that name. The file has
one `[Interface]` part about this machine, and one `[Peer]` part for each other machine:

| Setting | What it does |
|---|---|
| `Address` (Interface) | this machine's address inside the tunnel, with the network size, e.g. `10.99.0.1/24` |
| `ListenPort` (Interface) | the UDP port to wait on; the side that others connect to needs one |
| `PrivateKey` (Interface) | this machine's private key (the text, not a file name) |
| `PublicKey` (Peer) | the other machine's public key |
| `Endpoint` (Peer) | where to send packets for this peer: `host:port`. Only the side that starts needs it |
| `AllowedIPs` (Peer) | tunnel addresses that belong to this peer: where packets for them go, and which source addresses are accepted from it |
| `PersistentKeepalive` (Peer) | send a small packet every N seconds, so the connection stays fresh |

Lines that start with `#` are comments. The file holds the private key, so it must be root's only
(`chmod 600`).

```quiz
db's file has a `[Peer]` for web1 with `AllowedIPs = 10.99.0.2/32`. What happens to a packet that arrives through the tunnel from web1 with the source address 10.99.0.7?
- [x] db drops it: 10.99.0.7 is not one of web1's allowed addresses
- [ ] db accepts it: it came through the tunnel
- [ ] db sends it back to web1
> AllowedIPs works in both directions: it routes packets to the peer, and it filters what the peer may send.
```

## Up, down, and at boot

`sudo wg-quick up wg0` brings the interface up, `sudo wg-quick down wg0` removes it. For boot,
there is a systemd service per interface name, `wg-quick@NAME`; enable it as `wg-quick@wg0`:

```run
systemctl cat wg-quick@wg0 --no-pager | grep -E '^(After|Wants|ExecStart|ExecStop)'
```

`sudo wg show` lists the tunnels this machine has: its public key and port, and for each peer its
endpoint, the **latest handshake** (when the two sides last proved their keys to each other), and
the bytes sent and received. No tunnel exists yet:

```run
sudo wg show
```

A handshake happens only when there is something to send. Once both sides are up, a `ping` to the
other side's tunnel address is a quick way to start one.

## Where PostgreSQL listens

On **db**, see which addresses port 5432 is open on:

```run
sudo ss -ltnp 'sport = :5432'
```

`0.0.0.0` and `[::]` mean every address (IPv4 and IPv6). The setting is `listen_addresses`, a list
of addresses with commas; `localhost` is 127.0.0.1 and ::1. PostgreSQL reads it only when it starts,
so it needs a restart, not a reload:

```run
sudo -u postgres psql -tAc 'SHOW listen_addresses'
```

Settings can come from `postgresql.conf` or from a file in its `conf.d/` folder, and the last one
read wins. `pg_settings` tells which file and line the value in use comes from:

```run
sudo -u postgres psql -c "SELECT setting, sourcefile, sourceline FROM pg_settings WHERE name = 'listen_addresses'"
```

Which logins PostgreSQL lets in over the network is in `pg_hba.conf`. The view `pg_hba_file_rules`
shows the file's rules with their line numbers:

```run
sudo -u postgres psql -c 'SELECT line_number, type, database, user_name, address, netmask, auth_method FROM pg_hba_file_rules'
```

The last rule lets `shop` in from the whole shared network. One address alone is written with
`/32`, for example `10.99.0.2/32`.

## When PostgreSQL starts

PostgreSQL can only listen on `10.99.0.1` once that address exists, that is, once `wg0` is up. If
it starts first, it skips the missing address and runs without it. So the order at boot matters.

On Ubuntu, `postgresql.service` is only a wrapper that does nothing:

```run
systemctl cat postgresql --no-pager | grep -E '^(ExecStart|ExecReload)'
```

The real server is `postgresql@16-main.service` (version 16, cluster `main`), and it starts
**before** the wrapper. `systemctl list-dependencies --after` lists every unit it waits for. Is the
tunnel among them today?

```run
systemctl list-dependencies --after --plain postgresql@16-main | grep wg-quick || echo "it doesn't wait for the tunnel"
```

Two settings in a unit's `[Unit]` section change that: `After=X` (start only after X has started,
if both start) and `Requires=X` (starting me starts X too, and stopping X stops me). To add them
without touching the package's file, `sudo systemctl edit UNIT` opens a **drop-in**, an extra file
that systemd reads after the unit's own.

```quiz
You want PostgreSQL to start only after wg-quick@wg0 at boot. Which unit gets the drop-in?
- [x] postgresql@16-main, the server itself
- [ ] postgresql, the wrapper
- [ ] wg-quick@wg0
> The wrapper starts after the server. Waiting there changes nothing for the server.
```

## A firewall rule for one network card

Linux answers on any of its addresses, whichever network card a packet comes in on. So once db has
`10.99.0.1`, a machine on the shared network can send packets for `10.99.0.1` straight to db's
normal card, and PostgreSQL answers them, unless a firewall stops them. ufw can name the card. Try
it without changing anything (`--dry-run` only prints the rule):

```run
sudo ufw --dry-run allow in on lo to any port 5432 proto tcp | grep -- '-A ufw-user-input'
```

`-i lo`: only packets that come in on `lo`. A rule for one sender looks like
`allow from ADDRESS to any port PORT proto udp`; `getent hosts web1` prints web1's address.

```quiz
PostgreSQL listens only on 10.99.0.1. Why still allow 5432 only `in on wg0`?
- [x] A neighbour can send packets for 10.99.0.1 to db's normal card, and db would answer them
- [ ] It makes PostgreSQL faster
- [ ] WireGuard needs that rule to start
> Listening on the tunnel address is one wall; the rule for the card is the second.
```

## Proof on the wire

`tcpdump` shows the packets on one network card. On **web1**, this records 6 packets to or from port
5432 on the machine's normal card (the one with the default route), while the shop asks its database
whether it is ready:

```run
(sleep 2; curl -s -o /dev/null localhost:8080/actuator/health/readiness) & sudo timeout 15 tcpdump -nn -c 6 -i "$(ip route show default | awk '{print $5; exit}')" 'tcp port 5432'
```

Today you see the shop talk to db's address on port 5432. Once the tunnel works, the same card
carries only UDP packets to port 51820 (try `udp port 51820` instead), and `-i wg0` shows the
database traffic inside the tunnel.

## Clean up

On **db**:

```run
rm ~/practice.key ~/practice2.key
```

| Command | What it does |
|---|---|
| `wg genkey`, `wg pubkey` | make a private key; print the public key of a private key |
| `sudo wg show` | tunnels, peers, latest handshake |
| `sudo systemctl enable --now wg-quick@wg0` | bring up `/etc/wireguard/wg0.conf` now and at boot |
| `sudo ss -ltnp` | which program listens on which address and port |
| `sudo systemctl edit UNIT` | add a drop-in to a unit |
| `systemctl list-dependencies --after --plain UNIT` | what a unit waits for |
| `sudo ufw allow in on CARD to any port PORT proto tcp` | open a port on one network card only |
| `sudo tcpdump -nn -i CARD 'FILTER'` | watch packets on a card |
