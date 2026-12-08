# A deploy script that rolls back by itself

Last Friday someone put a broken build of the hello app live by hand at 6 pm, went home, and the
site was down all evening: nobody checked that it answered, and nobody remembered which version had
run before. Now the team wants one command that deploys a release, checks it, and puts the old one
back by itself when the new one is broken.

How the app is laid out on `web1`:

- Every build is a **release**: a folder `/opt/hello/releases/VERSION/` with the program `app` and
  a `VERSION` file. There are three: `1.0.0`, `1.1.0` and `1.2.0`.
- `/opt/hello/current` is a **symlink** (a small file that points to another path) to the release
  that should run. Right now it points to `1.0.0`.
- `hello.service` runs `/opt/hello/current/app`, which answers on port 8080: `/` with a greeting
  and `/health` with `{"status":"UP"}` when it works. systemd starts it again 2 seconds after a
  crash.
- `1.2.0` is a broken build: it starts and keeps running (systemd says `active`), but a database
  **migration** (a one-time change the new version makes to its data) fails, so its `/health`
  answers `503` and never `UP`. Only a real health check notices. That's useful: use it to test
  your rollback.

A running program keeps the file it was started from. Switching `current` changes what runs only
after `hello.service` is restarted.

## Your task
Write the script `/usr/local/bin/deploy`, run as root (`sudo deploy 1.1.0`), that:

1. Takes one argument, the version. A version that has no release folder (or no version at all)
   is refused with an error, **before** anything is changed: no switch, no restart.
2. Points `current` to the new release **in one step**: `current` is never missing, not even for a
   moment, and stays a symlink (no copied folders).
3. Restarts `hello.service` and waits until `http://127.0.0.1:8080/health` answers `UP`, for at
   most 30 seconds.
4. When it answers: exits with 0. When it doesn't: points `current` back to the release it pointed
   to before, restarts the app again, and exits with an error (an exit code other than 0).
5. Writes a line to `/var/log/deploy.log` for every attempt (also refused ones), with the version
   in it. Add the time and the result: the log is what you read on Monday morning.

## Done when
The check runs your script as root, the way `sudo deploy` does when you type it (only the variables
sudo sets, such as `PATH`, `HOME=/root` and `SUDO_USER=learner`; nothing from your shell; no
keyboard input), and starts each step from a known release itself:

- `/usr/local/bin/deploy` exists and can be run.
- From release 1.0.0: `deploy 1.1.0` exits with 0; then `current` is a symlink to
  `/opt/hello/releases/1.1.0`, and the program `hello.service` runs is 1.1.0 (already when deploy
  returns) and `/health` answers `UP`.
- From release 1.1.0: `deploy 1.2.0` exits with an error within 90 seconds; then `current` is a
  symlink to `releases/1.1.0` again, the 1.1.0 program runs (already when deploy returns), and
  `/health` answers `UP`.
- From release 1.0.0: `deploy 1.2.0` goes back to **1.0.0** the same way. "Back" means the release
  `current` pointed to before, not the newest release below 1.2.0.
- `deploy 9.9.9` and `deploy` with no version exit with an error and change nothing: `current` is
  the same and `hello.service` wasn't restarted.
- `current` is replaced in one step: the check watches with `strace` (a tool that shows the system
  calls a program makes) that deploy never deletes `current` or moves it away before the new one
  is in place.
- `/var/log/deploy.log` gets at least one new line with the version for each attempt with
  `1.1.0`, `1.2.0` and `9.9.9`.

After the check, `current` and the running release are put back as they were. The check's five
deploy runs do write to `/var/log/deploy.log` through your script, and those lines stay there: look
at them with `tail /var/log/deploy.log` to see what your script did during the check.

## Commands you'll use
`ls -l /opt/hello`, `readlink`, `ln -s`, `mv -T`, `systemctl restart hello`, `journalctl -u hello`,
`curl -fs http://127.0.0.1:8080/health`, `sudo nano /usr/local/bin/deploy`,
`sudo chmod +x /usr/local/bin/deploy`, `sudo deploy 1.1.0; echo $?`, `tail /var/log/deploy.log`.
