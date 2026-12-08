# A DNS server for the lab network with dnsmasq

The team is tired of typing IP addresses and of copying `/etc/hosts` from machine to machine every
time a server is added. They want one place for names: a small **DNS server** (a server that answers
"which address has this name?") on `lb` for the private domain `lab.internal`, and the other
machines asking it.

This lab has two machines, `lb` and `web1`, each with its own terminal tab. On `lb`, nginx serves a
small page. dnsmasq, a small DNS server, isn't installed yet.

## Your task
1. On **lb**, install **dnsmasq** and run it as a service that starts at boot.
2. dnsmasq answers for the domain `lab.internal` from lb's `/etc/hosts`: every machine listed there
   also has the name `NAME.lab.internal` (`web1` → `web1.lab.internal`).
3. Add the alias `shop.lab.internal` for lb (later labs put the shop behind lb).
4. Names under `lab.internal` that don't exist get the answer "no such name" from lb itself. lb
   never passes questions about `lab.internal` on to another DNS server: those names are private,
   and nobody outside knows them.
5. Don't fight **systemd-resolved** over port 53. systemd-resolved is Ubuntu's own resolver: it
   listens on `127.0.0.53` port 53 and answers every lookup lb itself makes. It keeps running and
   keeps answering. (Right after the install, dnsmasq fails to start; the tutorial shows why.)
6. On **web1**, send questions about `lab.internal` names to lb's dnsmasq with a **drop-in** for
   systemd-resolved (a small extra file in `/etc/systemd/resolved.conf.d/`). Don't add the names to
   web1's `/etc/hosts`: the point of DNS is that only lb knows them.

## Done when
On **lb**:
- dnsmasq is enabled (starts at boot) and running.
- systemd-resolved still runs and answers on `127.0.0.53`.
- `dig @LB_ADDRESS web1.lab.internal` (lb's network address, not `127.0.0.1`) answers with web1's
  address, and `dig @LB_ADDRESS shop.lab.internal` ends with lb's address.
- An unknown name like `nope.lab.internal` gets the status `NXDOMAIN` ("no such name"), and lb
  doesn't pass the question on to another DNS server. To see this, the check watches lb's DNS
  traffic with `tcpdump` while it asks.

On **web1**:
- `web1.lab.internal` resolves to web1's address and `shop.lab.internal` to lb's address
  (`getent hosts NAME`), through lb's DNS, not through web1's `/etc/hosts`. The check watches with
  `tcpdump` that web1 really sends these questions to lb (not to a DNS server of its own).
- `curl http://shop.lab.internal/` on web1 shows lb's page.

devlab writes the lab machines' names and addresses into each machine's `/etc/hosts` at every
Start. dnsmasq reads that file when it starts. If your computer restarts and the machines get new
addresses, restart dnsmasq on lb and put lb's new address on web1, or click **Reset**.

## Commands you'll use
`sudo apt install dnsmasq`, `systemctl status dnsmasq`, `journalctl -u dnsmasq`,
`sudo ss -lunp 'sport = :53'`, `sudo nano`, `sudo systemctl restart dnsmasq`,
`dig @SERVER NAME`, `resolvectl status`, `resolvectl query NAME`, `getent hosts NAME`,
`sudo systemctl restart systemd-resolved`, `curl`.
