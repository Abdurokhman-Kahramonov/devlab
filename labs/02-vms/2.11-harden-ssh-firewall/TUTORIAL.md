Hardening a server means closing what it doesn't need: logins that can be guessed, features
nobody uses, ports anyone can reach. In this lesson you find out which settings SSH really uses,
test settings before they go live, see what a new SSH connection is offered, and prepare firewall
rules without switching the firewall on yet.

Press **Run it** to try each command in the terminal on the right. Nothing here changes the
machine's SSH or firewall: you try settings in practice files in your home folder.

## What sshd really uses

The SSH server, **sshd**, reads `/etc/ssh/sshd_config`. Near its top, an `Include` line pulls in
the **drop-ins** (extra files) from `/etc/ssh/sshd_config.d/`:

```run
grep -n Include /etc/ssh/sshd_config && ls /etc/ssh/sshd_config.d/
```

So the drop-ins are read first, in name order (`10-…` before `50-…`), then the rest of
`sshd_config`. With so many files, reading them doesn't tell you the result. `sshd -T` (**t**est,
extended) prints every setting as sshd would use it, after reading all the files:

```run
sudo sshd -T | grep -E '^(passwordauthentication|permitrootlogin|x11forwarding|maxauthtries|kbdinteractiveauthentication) '
```

## The first value wins

Most programs keep the last value they read. sshd keeps the **first**. Try it with a practice file
that sets the same thing twice. `-f FILE` makes `sshd -T` read that file instead of the real one:

```run
printf 'X11Forwarding no\nX11Forwarding yes\n' > ~/first.conf && sudo sshd -T -f ~/first.conf | grep '^x11forwarding'
```

`no`: the second line was ignored. That's why a setting at the end of `sshd_config` loses against
the same setting in a drop-in.

```quiz
A drop-in `10-old.conf` says `MaxAuthTries 10`. You add `MaxAuthTries 3` at the end of `sshd_config`. What does sshd use?
- [x] 10, because sshd keeps the first value it reads and the drop-ins come first
- [ ] 3, because the last value wins
- [ ] It refuses to start
> Change the old file, or put yours in a drop-in whose name sorts before it, such as `00-…`.
```

## Test before you restart

A typo in the settings stops sshd from starting again, and then nobody can log in over SSH.
`sshd -t` checks the files and prints nothing when they are fine:

```run
printf 'PasswordAuthentcation no\n' > ~/broken.conf && sudo sshd -t -f ~/broken.conf; echo "exit code $?"
```

It names the file, the line and the bad word. When `sudo sshd -t` (the real files) is quiet,
`sudo systemctl restart ssh` applies the settings. Sessions that are already open stay open; only
new connections get the new settings.

## Which settings matter

| Setting | What it does |
|---|---|
| `PasswordAuthentication no` | no logins with a password, only with a key |
| `KbdInteractiveAuthentication no` | no "keyboard-interactive" logins, the other way to ask for a password |
| `PermitRootLogin prohibit-password` | root may log in only with a key (`sshd -T` shows `without-password`) |
| `X11Forwarding no` | no graphical programs over SSH (a server doesn't need it) |
| `MaxAuthTries 3` | a connection is closed after 3 failed login tries |

```quiz
devlab logs in to the lab machines as root with a key. What would `PermitRootLogin no` do here?
- [x] Lock devlab out at the next restart of ssh
- [ ] Nothing, keys always work
- [ ] Only block root passwords
> `prohibit-password` blocks root passwords and keeps key logins. A real server would use `no` and a normal user with sudo.
```

## What a new connection is offered

The files say what should happen; asking sshd shows what happens. Connect to this machine with no
way to log in (`PreferredAuthentications=none`), and `-v` prints what the server offers instead:

```run
ssh -v -o BatchMode=yes -o PreferredAuthentications=none -o StrictHostKeyChecking=no -o UserKnownHostsFile=/dev/null learner@127.0.0.1 true 2>&1 | grep 'can continue'
```

`publickey` is login with a key; `password` and `keyboard-interactive` both ask for a password. A
running sshd keeps offering what it started with until it is restarted.

## Firewall rules, tried out first

You know ufw from lab 1.8: `sudo ufw default deny incoming` blocks every incoming connection that
no rule allows, `sudo ufw allow 22/tcp` opens a port, `sudo ufw enable` switches it on. Right now
it is off:

```run
sudo ufw status verbose
```

A rule can also name who may connect. `--dry-run` shows the firewall lines a command would write,
without changing anything (the address here is just an example):

```run
sudo ufw --dry-run allow from 10.11.12.13 to any port 8080 proto tcp | grep -- '-A ufw-user-input'
```

Only connections from 10.11.12.13 to port 8080 would get in. To use lb's real address, look it up
by its name:

```run
getent hosts lb
```

```quiz
You are logged in over SSH. In which order do you switch on a firewall that denies by default?
- [x] Allow port 22 first, then `ufw enable`
- [ ] `ufw enable` first, then allow port 22
- [ ] The order doesn't matter
> Your open session survives, but every new SSH connection, devlab's too, is refused until 22 is allowed.
```

## Is a port reachable from here?

Try ports on the other machines by name. go-hello answers on 8080 of web1:

```run
curl -s -m 3 http://web1:8080/
```

For a port that doesn't speak HTTP, open a plain connection: bash can do that with
`/dev/tcp/HOST/PORT`, and `timeout 3` gives up after 3 seconds (a firewall that drops packets
never answers at all):

```run
timeout 3 bash -c 'exec 3<>/dev/tcp/web1/22' && echo "web1:22 open" || echo "web1:22 blocked or closed"
```

## Clean up

```run
rm ~/first.conf ~/broken.conf
```

| Command | What it does |
|---|---|
| `sudo sshd -T` | the settings sshd uses, after reading all its files |
| `sudo sshd -t` | check the files for errors before a restart |
| `sudo systemctl restart ssh` | apply the settings (open sessions stay) |
| `sudo ufw status verbose` | on or off, defaults, rules |
| `sudo ufw allow from ADDRESS to any port PORT proto tcp` | open a port for one address |
| `getent hosts NAME` | the address of a machine |
