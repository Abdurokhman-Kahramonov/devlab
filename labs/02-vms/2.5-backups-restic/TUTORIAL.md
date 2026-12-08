A backup you never tested is a hope, not a backup. In this lesson you use **restic** to back up a
practice folder, restore a file from an older snapshot, keep only the snapshots you need, and see
how **cron** runs a job at night, with much less around it than your terminal has.

Press **Run it** to try each command in the terminal on the right.

## Install restic

restic is one program file. Install it from Ubuntu's archive:

```run
sudo apt install -y restic
```

```run
restic version
```

restic keeps backups in a **repository**: a folder (or a cloud bucket) where it stores the data,
split into pieces, without duplicates, and **encrypted** with a password. Without the password
nobody can read it, not even you, so the password needs a safe home.

## A password file

restic reads the password from a file when you give it `--password-file`, so that nobody has to
type it at 2 in the morning. Make one with a random password:

```run
head -c 24 /dev/urandom | base64 > ~/practice-pass
```

Who can read it?

```run
ls -l ~/practice-pass
```

The first column is the **mode**: `rw-` for the owner, then the group, then everyone else. An `r`
in the last group means every user on the machine can read your password. `chmod 600` leaves read
and write for the owner only (`6` = read + write, `0` = nothing):

```run
chmod 600 ~/practice-pass
```

```run
ls -l ~/practice-pass
```

`-rw-------`: only you. For a file in `/root`, owned by root, that means only root.

```quiz
A password file shows `-rw-r--r-- 1 root root`. Who can read it?
- [x] Every user on the machine
- [ ] Only root
- [ ] Nobody, until you run chmod
> The last `r` is "others: read". chmod 600 removes it.
```

## A repository and a first snapshot

Some practice data to protect:

```run
mkdir -p ~/practice-data/notes
```

```run
echo 'buy green tea' > ~/practice-data/notes/todo.txt
```

restic needs to know the repository (`-r`) and the password on every command. In a terminal you
can set them once as **environment variables**, named values that every program you start from
this shell gets:

```run
export RESTIC_REPOSITORY=~/practice-repo RESTIC_PASSWORD_FILE=~/practice-pass
```

`init` creates the repository:

```run
restic init
```

`backup` makes a **snapshot**: the folder as it is right now. `--tag` puts a label on it:

```run
restic backup --tag first ~/practice-data
```

```run
restic snapshots
```

One line per snapshot: its **ID** (a short code that names it), the time, the host and the folder.

## Change, back up again

Change the file and make a second snapshot:

```run
echo 'buy green tea AND call the bank' > ~/practice-data/notes/todo.txt
```

```run
restic backup ~/practice-data
```

It says how many files were new, changed or unmodified: restic stores only what changed. Two
snapshots now:

```run
restic snapshots
```

## Find and restore

Which snapshots have a file? `find` searches all of them:

```run
restic find todo.txt
```

`ls` lists what one snapshot holds. `latest` means the newest snapshot:

```run
restic ls latest
```

`restore` copies files out of a snapshot into the folder given by `--target`. It recreates the
full path below it, so restoring into an empty folder never overwrites anything:

```run
restic restore latest --target /tmp/practice-restore
```

```run
cat /tmp/practice-restore/home/learner/practice-data/notes/todo.txt
```

That's the newest version. To get an older one, give its ID instead of `latest` (copy it from
`restic snapshots` or `restic find`). Here the tag picks it: `latest --tag first` is the newest
snapshot with that tag. `--include` restores just one file:

```run
restic restore latest --tag first --target /tmp/practice-old --include ~/practice-data/notes/todo.txt
```

```run
cat /tmp/practice-old/home/learner/practice-data/notes/todo.txt
```

The first version. `sha256sum` prints a **checksum** of a file: if two files have the same
checksum, they have the same bytes. A good way to prove a restore worked:

```run
sha256sum ~/practice-data/notes/todo.txt /tmp/practice-restore/home/learner/practice-data/notes/todo.txt
```

With `--target /` restic puts a file straight back where it was (as root for root's files).

```quiz
The newest snapshot was taken after a file was deleted. What do you restore from?
- [x] The newest snapshot that still has the file (`restic find` shows which)
- [ ] `latest`, it is always the best one
- [ ] The oldest snapshot
```

## Keep a few, forget the rest

Snapshots pile up. `forget` removes snapshots by a **policy**: rules that say which ones to keep.
The simplest is `--keep-last N`, the newest N snapshots. `--dry-run` only shows what it would do:

```run
restic forget --keep-last 1 --dry-run
```

It keeps the newer snapshot and would remove the first one. `forget` only removes the snapshot from
the list; `--prune` also deletes the data that no snapshot needs any more, which is what frees disk
space:

```run
restic forget --keep-last 1 --prune
```

```run
restic snapshots
```

Servers use rules by time. `--keep-daily 7` keeps the newest snapshot of each of the last 7 days
that have one, `--keep-weekly 4` the newest of each of the last 4 weeks; together, a nightly backup
keeps a week of daily snapshots plus a month of weekly ones. While a rule still has room (a young
repository with only a few days of snapshots), restic also keeps the oldest snapshot, so nothing is
thrown away too early.

```quiz
What does `restic forget` without `--prune` (and no separate `restic prune`) leave behind?
- [x] The data of the forgotten snapshots, still using disk space
- [ ] Nothing, the space is free at once
- [ ] The snapshots themselves
```

## Jobs on a schedule: cron

**cron** runs commands at fixed times. Each user has a **crontab** (cron table): one job per line,
five time fields, then the command:

| Field | What it does |
|---|---|
| minute | `0`-`59` |
| hour | `0`-`23` |
| day of month | `1`-`31` |
| month | `1`-`12` |
| day of week | `0`-`7` (0 and 7 are Sunday) |

`*` means "every". So `15 4 * * *` is every day at 04:15, and `* * * * *` is every minute.
`crontab -e` opens your crontab in an editor, `crontab -l` lists it; with `sudo` (`sudo crontab -e`)
it is root's, and the jobs run as root. Files in `/etc/cron.d/` have one more field, the user,
between the time and the command (and cron skips files there whose name has a dot).

Let a job show you what cron gives it. This puts one line, "every minute, save the environment
to a file", into your crontab (`crontab -` reads the new crontab from the pipe):

```run
echo '* * * * * env > /tmp/cron-env.txt' | crontab -
```

```run
crontab -l
```

Wait for the next full minute, then:

```run
cat /tmp/cron-env.txt
```

(If it isn't there yet, wait a little and run it again.) That's all a cron job gets: a `HOME`,
`SHELL=/bin/sh`, a `PATH`, a language setting, and no `RESTIC_REPOSITORY`: nothing you set in your
shell or in `~/.bashrc`. On Ubuntu, cron takes the `PATH` from `/etc/environment`; on many other
Linux systems a cron job gets only `PATH=/usr/bin:/bin`. A script that should work under any cron
doesn't count on more. Remove the practice job:

```run
crontab -r
```

```quiz
Which line runs a job every day at 02:30?
- [x] `30 2 * * *`
- [ ] `2 30 * * *`
- [ ] `30 2 1 * *`
> Minute first, then hour. `30 2 1 * *` runs only on the 1st of each month.
```

## The empty environment

`env -i` starts a command with an empty environment, plus the variables you name: the way to test
a script like cron runs it. Your shell knows the repository:

```run
echo "$RESTIC_REPOSITORY"
```

A cron job doesn't:

```run
env -i HOME=$HOME PATH=/usr/bin:/bin restic snapshots
```

`Fatal: Please specify repository location`. A script that works in your terminal but leans on
your shell's variables fails at night. A script for cron sets everything it uses itself (`-r` and
`--password-file`, or its own `export` lines at the top) and uses programs from `/usr/bin` and
`/bin`, or full paths.

## Exit codes

Every command ends with an **exit code**: `0` = success, anything else = a failure. `$?` holds the
last one. cron and monitoring tools look at the script's exit code, and a script's exit code is
that of its **last** command:

```run
bash -c 'false; echo done'; echo "exit code: $?"
```

`false` failed, but `echo done` worked, so the script says 0: a failed backup that looks fine.
`set -e` stops a script at the first failing command, with that command's code:

```run
bash -c 'set -e; false; echo done'; echo "exit code: $?"
```

In a script, `set -euo pipefail` at the top is the usual line: `-e` stop on errors, `-u` treat an
unset variable as an error, `-o pipefail` a failure anywhere in a pipe counts.

```quiz
A backup script's last line is `echo "backup finished"`. The restic command before it failed, and the script has no `set -e`. What exit code does cron see?
- [x] 0
- [ ] 1
- [ ] The same as restic's
```

## Clean up

Remove the practice files and forget the two variables:

```run
unset RESTIC_REPOSITORY RESTIC_PASSWORD_FILE
```

restic makes its repository files read-only, so delete the repository with `find … -delete`
(it doesn't ask about each read-only file, the way `rm -r` would):

```run
find ~/practice-repo -delete
```

```run
rm -r ~/practice-data ~/practice-pass /tmp/practice-restore /tmp/practice-old /tmp/cron-env.txt
```

## You're ready

| Command | What it does |
|---|---|
| `restic init -r REPO --password-file FILE` | Creates a repository |
| `restic backup FOLDER` | Makes a snapshot of a folder |
| `restic snapshots` / `restic ls ID` / `restic find NAME` | Lists snapshots / one snapshot's files / where a file is |
| `restic restore ID --target DIR --include PATH` | Restores (one file) from a snapshot |
| `restic forget --keep-daily 7 --keep-weekly 4 --prune` | Removes old snapshots and their data |
| `chmod 600 FILE` | Only the owner may read and write |
| `sudo crontab -e` | Edits root's cron jobs |
| `env -i HOME=/root PATH=/usr/bin:/bin SCRIPT` | Runs a script with a bare, cron-like environment |
| `set -euo pipefail` | Makes a script stop, and fail, at the first error |

Press **Go to practice**.
