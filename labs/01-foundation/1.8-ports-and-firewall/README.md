# Ports and the firewall

`lab1` runs the team's **inventory** service on port `8081`. A security scan also found something
else listening on port `9090` that nobody remembers installing. This lab uses two machines: `lab1`
and `lab2`, which plays "the rest of the network". Each has its own terminal tab.

## Your task
On `lab1`:
1. Find out which process listens on TCP port `9090`. Write its name (as `ss` shows it, for example
   `nginx`) as the only line of `~/answers/port-9090.txt`.
2. Turn on the firewall (`ufw`) so that from other machines:
   - SSH (port `22`) still works, **or you lock devlab and yourself out** of the VM
   - port `8081` (inventory) works
   - every other incoming connection is blocked, port `9090` included

Don't stop the process on `9090`: the owner is on holiday, so for now we just block it.

Then go to the `lab2` tab and test it from outside: `curl -m 3 http://lab1:8081/` should answer,
`curl -m 3 http://lab1:9090/` should not.

If you lock yourself out anyway, click **Reset**.

## Done when
- `port-9090.txt` names the process on port 9090, and it is still running.
- `ufw` is active, allows 22/tcp and 8081/tcp, and denies other incoming traffic by default.
- From `lab2`, port 8081 on `lab1` answers and port 9090 doesn't.

## Commands you'll use
`ss -ltnp` (`sudo` to see process names), `sudo ufw status verbose`, `sudo ufw allow`,
`sudo ufw default deny incoming`, `sudo ufw enable`, `curl -m 3`.
