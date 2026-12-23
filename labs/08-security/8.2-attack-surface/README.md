# Shrink the attack surface

Attack only your own lab machines. Scanning someone else's system without permission is a crime
in most countries.

**web1** has one job: it runs go-hello on port 8080 for **lb**. But over the months people tried
things on it and forgot them. A new colleague asks a simple question: "What can a stranger reach on
web1?" Nobody knows. The **attack surface** of a server is everything an attacker can talk to: every
open port is a door, and every door you don't need should be shut.

Two tools for this lab:
- **nmap** (on lb) knocks on ports from outside and tells which ones answer, and often which program
  answers.
- **fail2ban** (in web1's package cache) reads the log of failed logins and blocks an address that
  fails too often. Ubuntu's version bans an address after 5 failed SSH logins in 10 minutes, for 10
  minutes. Your team wants it stricter.

## Your task
1. **Look from outside.** From lb, scan **all** TCP ports of web1 with nmap. Besides SSH (22) and
   go-hello (8080), you will find more.
2. **Name them.** On web1, write `~/answers/ports.txt`: one line per unexpected port, the port
   first, then the program behind it and what it is. For example:
   `4444 telnetd, an old remote login`. When one program has two ports, say which is which.
3. **Close them at the source.** Each leftover must stop listening on web1's network addresses:
   either stop it and keep it from starting at boot, or make it listen on `127.0.0.1` only. A
   firewall in front is not enough here: the program would still be reachable for anyone who gets
   past it, and from web1 itself.
4. **fail2ban for SSH.** Install fail2ban on web1. Its `sshd` jail bans an address after **at most 3**
   failed logins within **10 minutes**, for **at least 1 hour**, and it never bans the address that
   devlab (and your terminal) connects from: put that address in the jail's `ignoreip`. Settings go
   in a file under `/etc/fail2ban/jail.d/`, not into `jail.conf`.

go-hello on 8080 keeps working for lb. Leave SSH's own settings as they are: lab 2.11 hardened them.
devlab logs in as root with a key to set up and check the labs; that is the one accepted exception
in this module (a real server would turn root login off).

## Done when
- From lb, the check's own scan of all TCP ports of web1 finds only 22 and 8080, and go-hello
  answers.
- On web1, none of the leftovers listens outside localhost. The check restarts those that still
  run first, and starts those that would start at boot for a moment.
- `~/answers/ports.txt` has a line for each unexpected port that starts with the port and says
  what runs there; for the two Java ports, which one is the HTTP/Actuator port and which the
  debug/JDWP port. A line for another port counts as wrong (lines for 22 and 8080 are ignored).
- fail2ban runs and starts at boot. The check restarts it, so settings that live only in memory
  don't count. Then:
  - the `sshd` jail is on, and counts failed logins over at least 10 minutes;
  - its `ignoreip` covers the address devlab's own SSH session comes from;
  - after 3 failed SSH logins from lb (as a user that doesn't exist), web1 blocks lb's SSH within
    30 seconds;
  - lb's ban lasts at least 1 hour. The check lifts it again at the end.

**After a restart** of a machine or of your computer, the machines can get new addresses. devlab
writes them into `/etc/hosts` when you click **Start machines**, not at Check. Click it first (it
keeps your work), **before you scan** or check anything again: until then `web1` can lead to a machine
that isn't yours. lb's check refuses to scan or log in to an address that may be wrong. devlab may also connect from a new address
then: update `ignoreip`.

## Commands you'll use
`nmap -p-`, `nmap -sV`, `sudo ss -ltnp`, `systemctl status PID`, `curl`, `sudo systemctl disable --now`,
`sudo nano`, `sudo apt install fail2ban`, `sudo fail2ban-client status sshd`,
`sudo fail2ban-client get sshd ignoreip`, `echo $SSH_CLIENT`.
