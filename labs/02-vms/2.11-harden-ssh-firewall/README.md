# Lock down SSH and the firewall

A security audit of the hello site came back red: all three servers accept SSH passwords (also
for root), nothing stops someone from guessing passwords for a long time, and every port of every
server is open to the whole network. You have one afternoon to fix it without taking the site
down.

The machines are the ones from lab 2.10, working: **lb** balances visitors on port 80 between
**web1** and **web2**, which run go-hello on port 8080. Every machine has its own terminal tab.

SSH reads its settings from `/etc/ssh/sshd_config` and the **drop-ins** (extra files) in
`/etc/ssh/sshd_config.d/`. Each machine has an old drop-in, `10-legacy.conf`, from a previous
provider. For each setting, `sshd` uses **the first value it reads**, not the last.

No account on these machines has a password, so the open door can't be used yet. Keep it that
way: don't set a password (`passwd`) while the old settings are still active.

## Your task
On **all three** machines:

1. Make SSH use these settings: no password logins (`PasswordAuthentication no`,
   `KbdInteractiveAuthentication no`), root only with a key (`PermitRootLogin prohibit-password`),
   no X11 forwarding, at most 3 login tries per connection (`MaxAuthTries`). The running `sshd`
   must use them, not only the files.
2. Turn on the firewall, **ufw**, so that it denies incoming connections by default and starts at
   boot. Then allow only what each machine needs:
   - **lb**: SSH (22) and the site (80), from everywhere.
   - **web1**, **web2**: SSH (22) from everywhere; go-hello's port 8080 **only from lb** (by lb's
     address: `getent hosts lb`).

The site must keep working the whole time.

**Why root stays allowed with a key here.** On a real server you would set `PermitRootLogin no`
and log in as a normal user with `sudo`. devlab itself logs in to the machines as root, with a key,
to set up and check the labs. `prohibit-password` keeps that working and still blocks every root
password. `PermitRootLogin no` would lock devlab out.

**Don't lock yourself out.** devlab and your terminal reach the machines over SSH from your own
computer:
- Allow 22 before you run `ufw enable`.
- Check a changed sshd setup with `sudo sshd -t` before you restart ssh.
- Use `allow` for port 22, not `limit`. `limit` blocks an address after 6 new connections in 30
  seconds, and devlab opens several for one Check.

If you lock yourself out anyway, the Check says that devlab could not reach the machine. Undo the
change in a terminal tab that is still open, or click **Reset** to start the lab over.

## Done when
On each of lb, web1 and web2:
- `sudo sshd -T` (the settings sshd really uses after reading all its files) shows
  `passwordauthentication no`, `kbdinteractiveauthentication no`,
  `permitrootlogin without-password` (that's how it shows `prohibit-password`),
  `x11forwarding no` and `maxauthtries` 3 or less.
- The running sshd offers a new connection only key login.
- ufw is active, enabled at boot, and denies incoming connections by default.

Tried over the network:
- From lb, go-hello on web1 and web2 answers on port 8080, and their port 22 answers.
- From web1, web2's port 8080 can't be reached, and the other way round.
- From web1 and web2, lb answers on ports 22 and 80, and `http://lb/` still reaches both web
  servers.
- A test service the check starts on port 9123 of web1 and web2 can't be reached from lb (it
  stops by itself after three minutes).

After a computer restart the machines get new addresses, and a rule with lb's old address no
longer matches: update it, or click Reset.

## Commands you'll use
`sudo sshd -T`, `sudo sshd -t`, `ls /etc/ssh/sshd_config.d/`, `sudo nano`,
`sudo systemctl restart ssh`, `sudo ufw status verbose`, `sudo ufw default deny incoming`,
`sudo ufw allow`, `sudo ufw enable`, `getent hosts lb`, `curl -m 3`.
