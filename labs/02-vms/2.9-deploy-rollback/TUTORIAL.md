Many teams deploy the same way: every build goes into its own folder, and one symlink says which
folder is live. Switching the link deploys; switching it back rolls back. In this lesson you look at
how hello is laid out, see which program really runs, switch symlinks safely in a practice folder,
watch a build that runs but doesn't work, and try the pieces a deploy script needs: refusing bad
input, waiting for a health check, and writing a log.

Press **Run it** to try each command in the terminal on the right.

## The releases

Each release is a folder with the program and a `VERSION` file:

```run
ls -l /opt/hello /opt/hello/releases
```

The `l` at the start of `current`'s line and the arrow mean it is a **symlink**: a tiny file that
only holds a path. `readlink` prints that path:

```run
readlink /opt/hello/current
```

The service doesn't know about versions at all. It runs whatever `current/app` is:

```run
systemctl cat hello
```

And the app answers its health check:

```run
curl -s http://127.0.0.1:8080/health
```

## What really runs

When a program starts, Linux follows the symlink once and opens the real file. After that, changing
the link doesn't change the running program. `/proc/PID/exe` shows the file a process really runs
(`systemctl show -p MainPID --value` prints the service's main process ID; `sudo` because the
process belongs to another user):

```run
sudo readlink /proc/$(systemctl show -p MainPID --value hello)/exe
```

It names the release folder, not `current`. So a deploy has two parts: switch the link, then
restart the service so a new process starts from the new folder.

```quiz
`current` points to 1.1.0, but nobody restarted hello since it pointed to 1.0.0. Which version answers?
- [x] 1.0.0, the program the running process was started from
- [ ] 1.1.0, because current points there
- [ ] None, the app stops when the link changes
> The process keeps the file it started from until it is restarted.
```

## Symlinks in a practice folder

Make two practice "releases" in your home folder (the `{a,b}` part makes both folders at once):

```run
mkdir -p ~/practice/releases/{a,b} && cd ~/practice
```

```run
echo 'release a' > releases/a/name && echo 'release b' > releases/b/name
```

`ln -s TARGET NAME` makes a symlink called NAME that points to TARGET:

```run
ln -s releases/a current
```

```run
ls -l && cat current/name
```

Reading `current/name` follows the link into `releases/a`.

## Switching in one step

The obvious way to switch is to delete the link and make a new one. Between the two commands there
is **no** `current` at all, and a request or a service restart that comes in that moment fails.
Busy servers hit such moments.

The safe way uses **rename**: Linux replaces a name with another in one step, so `current` is
always either the old link or the new one. Make the new link under another name first:

```run
ln -s releases/b next
```

Now watch out. `mv next current` looks right, but `current` points to a folder, and `mv` moves
things *into* folders:

```run
mv next current && ls -l releases/a
```

`next` ended up inside `releases/a`, and `current` didn't change. Clean that up and try again with
`-T`, which tells `mv` to treat `current` as a plain name, not as a folder:

```run
rm releases/a/next && ln -s releases/b next
```

```run
mv -T next current && ls -l && cat current/name
```

`current` now points to `releases/b`, and there was never a moment without it.

```quiz
Why `mv -T next current` and not `mv next current`?
- [x] Without -T, mv moves `next` into the folder current points to
- [ ] Without -T, mv copies the files
- [ ] -T makes mv faster
```

## Watching it with strace

**strace** shows the system calls a program makes: the requests it sends to the Linux kernel, like
"delete this name" (`unlink`) or "rename this" (`rename`). `-f` follows the programs it starts,
`-e trace=…` picks the calls to show. First the delete-and-recreate way:

```run
strace -f -e trace=unlink,unlinkat,symlink,symlinkat sh -c 'rm current && ln -s releases/a current'
```

An `unlinkat(…"current"…) = 0`: from that line until the `symlinkat` below it, `current` didn't
exist. Now the rename way:

```run
ln -s releases/b next && strace -e trace=unlink,unlinkat,rename,renameat,renameat2 mv -T next current
```

A rename onto `current`, and no `unlink` of it. What about `ln -sfn` (`-f` replaces an existing
name, `-n` treats `current` as a name, not as the folder it points to)?

```run
strace -e trace=unlink,unlinkat,symlinkat,renameat,renameat2 ln -sfn releases/a current
```

This version of `ln` first tries to make `current` (it exists), then makes the link under a random
temporary name and renames it over `current`: the same two steps. Older versions deleted `current`
first, which is why many deploy scripts do the two steps themselves. The check of this lab watches
your deploy script the same way.

## A build that runs but doesn't work

`systemctl is-active` says whether systemd thinks a service runs. That's not the same as "it
works". Start the broken 1.2.0 program as a temporary service with `systemd-run` (as in lab 2.4),
on port 8097 so it doesn't get in hello's way:

```run
sudo systemd-run --unit=broken -p DynamicUser=yes -p Environment=PORT=8097 /opt/hello/releases/1.2.0/app && systemctl is-active broken
```

`active`. Ask a few more times, once a second:

```run
for i in 1 2 3 4; do echo "$(systemctl is-active broken)"; sleep 1; done
```

Still `active`: the process runs and doesn't crash. Now ask the app itself. `-w '%{http_code}'`
prints the HTTP status code (200 means OK, 5xx means a server error):

```run
curl -s -m 2 -o /dev/null -w '%{http_code}\n' http://127.0.0.1:8097/health; curl -s -m 2 http://127.0.0.1:8097/health; echo
```

`503 Service Unavailable`: the app is up, but says it can't serve. `curl -f` turns such an answer
into an error, so its exit code tells a script the same thing:

```run
curl -fs -m 2 http://127.0.0.1:8097/health; echo "exit code $?"
```

The service log says why:

```run
journalctl -u broken -n 6 --no-pager
```

```run
sudo systemctl stop broken
```

A script that trusted `is-active` would have called 1.2.0 a success. Ask the app itself: its
`/health` page.

```quiz
How does a deploy script know the new release works?
- [x] It asks the app's health check until it answers, or until time runs out
- [ ] systemctl restart exited with 0
- [ ] systemctl is-active says active right after the restart
```

## Refusing bad input

A script gets its arguments as `$1`, `$2`, …, and their number as `$#`. Check them before you
change anything. `[ -x PATH ]` is true when PATH exists and can be run:

```run
v=9.9.9; if [ -x /opt/hello/releases/$v/app ]; then echo "release $v exists"; else echo "no release $v"; fi
```

An empty version is sneaky: `/opt/hello/releases//app` doesn't exist, but `/opt/hello/releases/`
does, and a script that only tests the folder would switch to it. A **pattern** keeps such names
out: `[[ TEXT =~ REGEX ]]` is true when the text matches. `^[0-9]+\.[0-9]+\.[0-9]+$` means "digits,
dot, digits, dot, digits, nothing else":

```run
for v in 1.1.0 '' ../.. 1.1; do if [[ $v =~ ^[0-9]+\.[0-9]+\.[0-9]+$ ]]; then echo "'$v' looks like a version"; else echo "'$v' refused"; fi; done
```

A script tells its caller how it went with its **exit code**: `exit 0` for success, anything else
for an error. `$?` shows the last one:

```run
bash -c 'exit 3'; echo "exit code $?"
```

```quiz
`deploy 9.9.9` finds no such release. What should happen?
- [x] Write a log line, print an error and exit non-zero, before switching or restarting anything
- [ ] Switch to it anyway and let the health check fail
- [ ] Exit with 0 because nothing broke
```

## Waiting for health

`curl -f` exits non-zero when the server answers with an error, and it also fails when nobody
listens. `-m 2` gives up after 2 seconds:

```run
curl -fs -m 2 http://127.0.0.1:8080/health; echo " exit code $?"
```

Nothing listens on port 8099, so this one fails at once:

```run
curl -fs -m 2 http://127.0.0.1:8099/health; echo " exit code $?"
```

A loop asks again every second until it works or the time is up. `$SECONDS` is the number of
seconds the shell has been running, so `deadline=$((SECONDS + 5))` means "5 seconds from now":

```run
deadline=$((SECONDS + 5)); until curl -fs -m 1 http://127.0.0.1:8099/health; do if [ $SECONDS -ge $deadline ]; then echo "no answer in 5 s"; break; fi; sleep 1; done
```

In a script you'd put such a loop in a function that returns 0 (healthy) or 1 (gave up).

## A log line per attempt

`>>` adds a line to the end of a file (`>` would replace the file). `date -Is` prints the time in a
standard form that sorts well:

```run
echo "$(date -Is) deploy 1.4.0: OK" >> ~/practice/deploy.log && echo "$(date -Is) deploy 9.9.9: refused" >> ~/practice/deploy.log
```

```run
cat ~/practice/deploy.log
```

Log every attempt, also the refused ones: "someone tried to deploy 9.9.9 at 3 am" is exactly what
you want to find later. The real log, `/var/log/deploy.log`, belongs to root: your script runs as
root, so it can write there.

## Clean up

```run
cd ~ && rm -r ~/practice
```

## You're ready

| Command | What it does |
|---|---|
| `readlink LINK` | Prints where a symlink points |
| `ln -s TARGET NAME` | Makes a symlink NAME that points to TARGET |
| `mv -T NEW current` | Renames NEW over `current` in one step |
| `sudo readlink /proc/PID/exe` | The file a process really runs |
| `strace -f -e trace=… COMMAND` | Shows the system calls a command makes |
| `[ -x PATH ]` / `[[ $v =~ REGEX ]]` | Tests a path / a pattern before acting |
| `curl -fs -m 2 URL` | Fails when the page doesn't answer properly in 2 s |
| `exit 1`, `echo $?` | Ends a script with an error code / shows the last one |
| `echo "$(date -Is) …" >> FILE` | Adds a timestamped line to a log |

Press **Go to practice**.
