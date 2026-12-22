Attack only your own lab machines. Trying the same against someone else's system without permission
is a crime in most countries.

This is the boss of the module: you know most of the tools already. This short lesson shows **how to do
an audit**, so that you don't just look around and hope. You practise with small examples of your own.
The shop stays untouched.

This lab has three machines, `lb`, `web1` and `db`, each with its own terminal tab. **Run it** types
into the tab that is open. If the lesson names no machine, any tab is fine.

## Rules first

"Is this server safe?" has no answer. "Does this server follow our rules?" has one. So an audit starts
with rules, and then asks the same three questions for each of them:

| Question | Example |
|---|---|
| What is **true** now? | Port 6000 is open for everybody |
| What **should** be true? | Only the machine `app` uses port 6000 |
| What can an attacker **do** with the difference? | Read all messages, without a password |

If there is no difference, it isn't a finding, even if it looks strange. And if there is one, write it
down **before** you repair it. Afterwards you can't see it any more.

```quiz
You find a program that listens on 127.0.0.1:7000. The team says: "Yes, that's our test tool, only for this machine." What is it in your report?
- [x] Not a weakness: it is known, and nobody outside can reach it
- [ ] A weakness, because every open port is one
- [ ] A reason to delete the program
> An auditor who breaks things that are needed isn't asked again.
```

## Outside and inside

From **outside** you see what an attacker sees first. On **lb** there is `nmap`. Try it on lb itself:

```run
nmap -Pn -F localhost
```

(`-F` tries only the 100 most common ports. For an audit, take `-p-`: all of them. That takes about two
minutes, and nothing moves on the screen meanwhile.)

From **inside** you see why. `ss` shows which program listens where, and the firewall says who may
come in:

```run
sudo ss -ltn
```

```run
sudo ufw status numbered
```

`Anywhere` in the column `From` means: everybody. To change a rule without a gap, first add the new one,
and then delete the old one, for example (don't run these):

```
sudo ufw allow from 10.1.2.3 to any port 6000 proto tcp
sudo ufw delete allow 6000/tcp
```

## Who can read it, who can change it?

`ls -l` shows the rights in three groups: the owner, the group, and **everybody else**. Make two
files with wrong rights, on **lb**:

```run
mkdir -p ~/practice && cd ~/practice && echo 'PASSWORD=tea' > secret.env && echo 'echo hello' > job.sh && chmod 644 secret.env && chmod 777 job.sh && ls -l
```

The last three letters are for everybody: `r--` can read, `rwx` can also change. You don't have to look at
every file yourself. `find` searches by rights: `-o=w` means "everybody can write".

```run
find ~/practice -type f -perm -o=w
```

The best test is to try it, as a user without any rights. Every Linux has one, `nobody`:

```run
sudo -u nobody cat /etc/shadow
```

`Permission denied` is what you want to see for a file with passwords in it. Now take the rights away
from the others:

```run
chmod 600 ~/practice/secret.env && chmod 755 ~/practice/job.sh && ls -l ~/practice
```

```quiz
Root starts `/opt/job.sh` every hour, and its rights are `-rwxrwxrwx`. What can an ordinary user do?
- [x] Write own commands into the file, and root runs them within an hour
- [ ] Only read the file
- [ ] Nothing, because only root may start it
> Who can change what root runs, is root.
```

## Copies

People make copies before they change something: `.bak`, `.old`, a file with a date. The copy keeps the
secret, but nobody thinks of its rights. So when you find a secret, search for the secret itself too, not
only for the file:

```run
cp ~/practice/secret.env ~/practice/notes.old && grep -rl 'PASSWORD=tea' ~/practice
```

`-r` looks into all folders below, `-l` shows only the names of the files.

## Whose key is it?

Who may log in with a key is written in the file `~/.ssh/authorized_keys` of each user, one key in each
line. The last word is a note that says whose it is. Your own (the note stands before the brackets):

```run
ssh-keygen -lf ~/.ssh/authorized_keys
```

The note is only text, and anybody can write anything there. So for every key ask: do we know it, and
is it still needed? When somebody leaves, the key stays until someone deletes it.

**Take care with root's file.** devlab comes in with a key from there. Before you save the file, look
twice at which line you delete.

## Ask the program, not the file

A setting can be in many files, and only one of them wins. So ask the program what it really uses.
sshd does that with `-T`. For example its port, and how many login tries it allows:

```run
sudo sshd -T | grep -E '^(port|maxauthtries)'
```

You can also ask from outside, like an attacker: with `none`, `ssh` tries no key and no password, and the
server answers what it would accept. On **web1**:

```run
ssh -v -o PreferredAuthentications=none -o StrictHostKeyChecking=no nobody@localhost 2>&1 | grep 'can continue'
```

`publickey` alone means: only with a key.

```quiz
You write `PasswordAuthentication no` into a new file, but `sshd -T` still says `yes`. Why?
- [x] sshd keeps the first value it reads, and another file comes first
- [ ] `sshd -T` shows the settings of yesterday
- [ ] The setting works only for root
> The files in `/etc/ssh/sshd_config.d/` are read in the order of their names.
```

## Close it at the source

Often there are two places for a repair. A page of an app that nobody outside should see can be closed in
nginx, or switched off in the app. nginx compares the **text** of the address, and the same page can have
many texts: `/admin/users`, `//admin/users`, `/admin;x=1/users`. If one of them is forgotten, the door is
still open. If the page is off in the app, no text opens it.

The firewall and the program's own access list work in the same way: the first wall is good, a second one
behind it is better.

## Don't break the shop

- Test before a restart: `sudo nginx -t`, `sudo sshd -t`. A server with a mistake in its settings doesn't
  come back.
- **Reload** instead of restart, where the program can do it (nginx, PostgreSQL): nobody notices.
- One change, then look: does the shop still answer?

```run
curl -s -o /dev/null -w 'HTTP %{http_code}\n' http://lb/api/products
```

## The report

Short and clear is best. For each finding three lines: what it is and where, what an attacker could do with
it, how it was repaired. For example:

```
1. app, port 6000: open for everybody.
   Risk: anybody in the network reads all messages.
   Fix: the firewall lets only the machine `web` in.
```

Clean up your examples, in the tab where you made them (**lb**, if you followed the lesson there):

```run
cd ~ && rm -rf ~/practice
```

Now open **Practice**. Six rules, six weaknesses, three machines.
