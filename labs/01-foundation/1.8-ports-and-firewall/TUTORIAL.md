Programs that serve others over the network **listen** on a **port**. A **firewall** decides which
of those ports the outside world may reach. In this lesson you learn to see what listens on a
machine, and how to open only the doors you want with `ufw`.

This lab has two machines, `lab1` and `lab2`, each with its own terminal tab. **Run it** types into
the tab that is open, so check which tab you're on. Everything below runs on `lab1`.

## Addresses and ports

Think of a machine as a building:

- its **IP address** (like `10.97.0.12`) is the street address, and its **name** (like `lab1`) is
  an easier way to say it
- a **port** is a numbered door: each network program waits behind its own door

Some well-known doors: `22` SSH (remote login), `80` web, `443` secure web, `5432` PostgreSQL.
Anything can use other numbers, like `8080` or `8081`.

A program waiting at a door is **listening** on that port. `ss -ltn` lists the **l**istening
**T**CP ports with **n**umbers:

```run
ss -ltn
```

In the `Local Address:Port` column, `0.0.0.0:22` means "port 22, open on every network", and
`[::]:22` is the same for the newer IPv6 addresses. `127.0.0.1:…` means "only reachable from this
machine itself".

**TCP** is the usual way programs connect (web, SSH, databases); that's what the `t` in `-ltn` and the
`/tcp` in firewall rules refer to.

```quiz
A web app listens on port 5000. What does that mean?
- [x] It waits for connections at door number 5000 of this machine
- [ ] It sends 5000 messages per second
- [ ] It uses 5000 MB of memory
```

## Which program is that? `ss -p`

Add `p` for the **p**rocess. Programs of other users are hidden unless you use `sudo`:

```run
sudo ss -ltnp
```

The last column says who listens, like `users:(("sshd",pid=812,fd=3))`: the program name in quotes,
then its PID. `grep` picks the line for one port, here SSH on port 22:

```run
sudo ss -ltnp | grep ':22 '
```

```quiz
In `users:(("nginx",pid=1234,fd=6))`, what is the program's name?
- [x] `nginx`
- [ ] `1234`
- [ ] `users`
```

## Talking to a port: `curl`

`curl` connects to a web port and prints the answer. `-m 3` gives up after 3 seconds instead of
waiting a long time. The inventory service of this lab listens on 8081:

```run
curl -m 3 http://localhost:8081/
```

A port where **nothing** listens answers at once with an error:

```run
curl -m 3 http://localhost:7777/
```

`Couldn't connect to server` means "this door has nobody behind it" (in the logs of other programs
the same thing is called `Connection refused`). Remember the other failure, a
**timeout** (`Connection timed out` after `-m 3`): that's what a firewall that **drops** traffic
looks like from outside.

```quiz
`curl` waits 3 seconds and then reports a timeout. What is the most likely reason?
- [x] A firewall drops the connection
- [ ] Nothing listens on that port
- [ ] The page is empty
> With no firewall in the way, a closed port is refused at once. Silence until the timeout usually
> means something drops the packets.
```

## The firewall: `ufw`

`ufw` ("**u**ncomplicated **f**ire**w**all") is Ubuntu's friendly firewall. It works with **rules**:

- a **default** for incoming connections, usually `deny`: every door closed
- **allow** rules that open single doors, like `22/tcp`

Have a look at its state (it starts switched off):

```run
sudo ufw status verbose
```

The commands you'll use:

| Command | What it does |
|---|---|
| `sudo ufw allow 443/tcp` | Opens door 443 (secure web) for TCP |
| `sudo ufw default deny incoming` | Closes every door that has no allow rule |
| `sudo ufw enable` | Switches the firewall on; it asks `Proceed with operation (y\|n)?`, type `y` and Enter |
| `sudo ufw status verbose` | Shows if it's on, the defaults, and the rules |
| `sudo ufw delete allow 443/tcp` | Removes a rule again |

```quiz
The default is `deny incoming` and you allow `80/tcp`. Can others reach port 9000?
- [x] No, only port 80 is open
- [ ] Yes, deny only applies to port 80
- [ ] Yes, ufw blocks only outgoing traffic
```

## Don't lock yourself out

The terminal on the right reaches this machine over **SSH, port 22**. If you switch on a firewall
that denies everything without allowing 22, every **new** SSH connection is blocked: devlab can't run
Check any more, and the next time the terminal reconnects, you are locked out.

So the order matters:

1. **allow** what must keep working (22 first!)
2. set the **default** to deny
3. only then **enable**
4. check with `status`, and test from **another** machine

If it goes wrong anyway, the **Reset** button gives you a clean machine.

```quiz
You're about to run `sudo ufw enable` on a server you reach over SSH. What must be allowed first?
- [x] `22/tcp`, or you cut off your own connection
- [ ] `80/tcp`
- [ ] Nothing, ufw never blocks SSH
```

## Testing from outside

A firewall only filters traffic that **comes from other machines**: `curl localhost` on `lab1`
itself always gets through. To test it for real, switch to the **`lab2`** tab and try the port of
`lab1` from there, for example `curl -m 3 http://lab1:PORT/`. Allowed ports answer; blocked ones time
out.

## You're ready

| Command | What it does |
|---|---|
| `sudo ss -ltnp` | What listens on which port, and which program |
| `curl -m 3 http://HOST:PORT/` | Tries a web port, giving up after 3 seconds |
| `sudo ufw allow PORT/tcp` | Opens one door |
| `sudo ufw default deny incoming` | Closes all others |
| `sudo ufw enable` | Switches the firewall on, **after** allowing 22 |
| `sudo ufw status verbose` | Shows the result |

Press **Go to practice**.
