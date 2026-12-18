# A private network for the database

Attack only your own lab machines. Trying the same against someone else's system without
permission is a crime in most countries.

The shop moved to a cheap provider. The bill is small, but the provider has **no private
network**: all customers' machines share one network. The shop on **web1** talks to PostgreSQL on
**db** across it, and PostgreSQL listens on every address of db and lets in anyone on that network
who knows the password. **lb** is another customer's machine on the same network: it can knock on
port 5432 and try passwords all day. The shop's connection is encrypted, but with a certificate
nobody checks, so a machine in the middle could pretend to be db.

You will build your own private network: a **WireGuard tunnel** between db and web1. WireGuard is
a VPN (virtual private network): it puts the traffic between two machines into encrypted UDP
packets, and each side proves who it is with a **key pair** (a private key that never leaves the
machine, and a public key that you give to the other side).

The plan your team agreed on:

| | db | web1 |
|---|---|---|
| tunnel interface | `wg0` | `wg0` |
| tunnel address | `10.99.0.1/24` | `10.99.0.2/24` |
| WireGuard port | listens on UDP **51820** | connects to `db:51820` |

`wireguard-tools` is in the machines' package cache: `sudo apt install wireguard-tools`.

## Your task
1. **The tunnel.** On db and on web1, make the machine's own key pair, keep the private key readable
   by root only, and bring up `wg0` as planned, each side with the other's public key. It starts
   at boot (`wg-quick@wg0`).
2. **PostgreSQL only in the tunnel.** On db, PostgreSQL listens only on localhost and `10.99.0.1`.
   `pg_hba.conf` lets `shop` in over the network only from web1's tunnel address `10.99.0.2` (the
   old rule for the whole shared network goes). At boot, PostgreSQL must start after the tunnel,
   because its address exists only once `wg0` is up.
3. **The shop uses the tunnel.** On web1, the shop connects to `10.99.0.1` (its settings are in
   `/etc/shop/shop.env`).
4. **A firewall on db.** ufw denies incoming connections by default and starts at boot. It allows
   SSH (22) from anywhere on the network (the check reaches db through it from web1 and lb),
   WireGuard's port 51820/udp **only from web1**, and PostgreSQL's 5432 **only on `wg0`**.

**Don't lock yourself out.** devlab and your terminal reach db over SSH: allow 22 before
`sudo ufw enable`. SSH stays open on purpose: devlab logs in as root with a key to set up and check
the labs. That is the one accepted exception in this module; a real server would turn root login
off (`PermitRootLogin no`).

## Done when
The check restarts WireGuard and PostgreSQL on db (together, as a boot does), and WireGuard and the
shop on web1, before it looks. Then:
- On both machines `wg0` is up with its planned address and enabled at boot, and the private key
  is only in files that only root can read.
- web1 and db made a handshake in the last 2 minutes, so each knows the other's public key: web1
  sees its peer at db's address, and db sees web1 coming from web1's address.
- PostgreSQL listens on localhost and `10.99.0.1` and on nothing else, and is ordered after
  `wg-quick@wg0` at boot. `pg_hba.conf` has no network rule for `shop` but the one for `10.99.0.2`,
  and a login as `shop` from db's own tunnel address `10.99.0.1` is refused.
- The shop is ready, its connections go to `10.99.0.1`, and PostgreSQL sees them coming from
  `10.99.0.2`.
- While the shop restarts, a capture on web1's normal network card shows WireGuard packets and no
  direct PostgreSQL connection (TCP 5432).
- From web1, db's normal address doesn't answer on 5432.
- From lb, db's 5432 doesn't answer, not even when lb sends packets for `10.99.0.1` straight to db.
  WireGuard packets from lb don't get past db's firewall.
- ufw on db is active, enabled at boot, and denies by default.

**After a restart** of a machine or of your computer, the machines can get new addresses. devlab
writes them into `/etc/hosts` when you click **Start machines**, not at Check, so click **Start
machines** first (it keeps your work), then Check. Until then the check refuses to test against
an address that may belong to another machine now. A new address also matters for your own work:
db's ufw rule for web1's old address no longer matches (update it), and web1 keeps sending to db's
old address until `wg-quick@wg0` restarts.

## Commands you'll use
`sudo apt install wireguard-tools`, `wg genkey`, `wg pubkey`, `sudo nano /etc/wireguard/wg0.conf`,
`sudo systemctl enable --now wg-quick@wg0`, `sudo wg show`, `ss -ltn`, `sudo -u postgres psql`,
`sudo systemctl edit`, `sudo ufw`, `sudo tcpdump`, `curl`.
