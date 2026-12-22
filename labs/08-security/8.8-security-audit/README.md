# Boss: the security audit

Attack only your own lab machines. Trying the same against someone else's system without
permission is a crime in most countries.

Acme Tea Co. wants to sell its tea through a big partner. The partner's first question: "When was
the last security audit of your shop?" An **audit** is a careful check of a system against the rules
it should follow. There has never been one. Now it's your job.

The shop runs on three machines, each with its own terminal tab, and it works:

| Machine | What it does |
|---|---|
| **lb** | nginx on port 80; it passes every request on to the shop. `nmap` is installed here |
| **web1** | the shop, `shop.service`, on port 8080 |
| **db** | PostgreSQL, port 5432, with the database `shop` |

Many people worked on these machines over the years, often in a hurry. You will find **six
weaknesses**, each in another place. And some things only look dangerous: they are there on purpose.

## The company's rules
1. Visitors use the shop on lb, port 80. What is meant only for the shop's own team, for example its
   settings or its memory, never goes out to them.
2. Only web1 talks to PostgreSQL. For every other machine, that port doesn't even open.
3. SSH (port 22) is open on all three machines, and people log in **only with a key**, never with a
   password.
4. Only devlab logs in as root. Who has left the company has no way in any more.
5. A password is readable only for those who need it. That is also true for old copies.
6. What root runs, only root can change.

## What the team tells you
- **devlab** logs in as root with its key, to set up and check the labs. Its key ends in `devlab`.
  This is the one accepted exception: a real server would turn root login off. **Never remove this
  key**, and keep `PermitRootLogin prohibit-password` and SSH open on all machines. Without the key or
  the setting, devlab can't get in: repair it in your terminal. If SSH itself is closed, your terminal
  can't get in either, and only **Reset** helps. Don't slow SSH down with `ufw limit` either: devlab
  connects often. (If a key ends in
  `ubuntu@localhost`, leave it too. It belongs to the program that runs the machines.)
- You are `learner`, and may use `sudo` for everything. That stays so.
- The **monitoring** reads its numbers on db itself, from a small program that listens only there.
- The **backup** of the database runs every night at 02:30, as `shop-backup`, and puts its files into
  `/var/backups/shop` on db. It has to go on.
- The shop's health page and its counters (`/actuator/health`, `/actuator/prometheus`) may be seen by
  everybody. They hold no secrets. The other
  pages under `/actuator` are for the team.
- Inside the network, the shop's port 8080 on web1 is open on purpose.

## Your task
1. **Audit** the three machines. Look from outside and from inside, and compare with the rules.
2. **Repair** the six weaknesses, so that they stay repaired after a restart. Customers are buying:
   test before you restart something, and restart only what you have to. (A restart of the shop takes
   up to a minute. That is accepted.)
3. Write the **report**, `~/audit.md` on **lb**: for each finding what it is, what an attacker could
   do with it, and how you repaired it.

## Done when
- All six rules are true. Mostly, the check doesn't read your settings, it attacks: from lb and web1 it
  tries the other machines, and on the machines it tries things as a user without any rights.
- The check restarts PostgreSQL, SSH on lb, nginx and the shop first. All of them come back, and start
  at boot.
- The shop shows all its products through lb, and none is lost from the database.
- The backup still works: the check starts its job once.
- What is there on purpose is still there.
- `~/audit.md` isn't empty. devlab doesn't read it, so read it once more yourself: are there six
  findings?

The check takes one to three minutes. The shop is away for a moment during that time.

**After a restart** of a machine or of your computer, the machines can get new addresses. Click
**Start machines** first (it keeps your work), before you scan, test or check anything again: until then
a name like `db` can lead to a machine that isn't yours. If one of your firewall rules has the old
address of a machine in it, update the rule. nginx also has to learn the new address of web1:
`sudo systemctl reload nginx` on lb.

## Commands you'll use
`nmap -Pn`, `curl`, `sudo ss -ltnp`, `sudo ufw status`, `sudo ufw allow from`, `sudo sshd -T`, `sudo cat`, `find`, `ls -l`, `chmod`,
`systemctl cat`, `sudo nginx -t`, `sudo nano`.
