# Nightly backups with restic

Monday morning, accounting calls: they need the signed 2025 supply contract, and
`/srv/appdata/contracts/2025-annual.pdf` is gone. Nobody knows when it went. When the app moved to
`web1` last month, its nightly backup job didn't come along, so `web1` has no backups at all. The
old server's backups are still on the backup disk.

On `web1`:

- `/srv/appdata` is the app's data (config, database file, uploads, contracts).
- `/backup` is a separate **backup disk** (500 MB). Read `/backup/README.txt`.
- `/backup/old-repo` is the old server's **restic repository**: the place where restic keeps its
  backups. Its password is in `/root/old-repo-password`.

**restic** is a backup program. Each backup it makes is a **snapshot**: the folder as it was at
that moment. It stores only what changed since the last snapshot, and encrypts everything with
the repository's password.

## Your task
1. Install restic.
2. Create a new repository at `/backup/restic`. Its password goes in the file
   `/root/.restic-password`, which only root can read (mode `600`).
3. Write `/usr/local/bin/backup.sh` (executable) that backs up `/srv/appdata` into that
   repository, then removes old snapshots with the policy "keep one per day for 7 days and one per
   week for 4 weeks" (`restic forget --keep-daily 7 --keep-weekly 4`) and frees their space
   (`--prune`). When something fails, the script must end with an exit code other than 0, so a
   failed backup doesn't look like a good one.
4. Let **cron** (the program that runs jobs on a schedule) run it as root every day at 02:30.
5. Bring the lost contract back to `/srv/appdata/contracts/2025-annual.pdf`. Accounting needs the
   **newest** version the old backups have of it, not an earlier draft.

cron starts jobs with an almost empty environment: a `HOME`, a `PATH`, and none of the variables
you set in your shell or in `.bashrc`. (On Ubuntu the `PATH` comes from `/etc/environment`; on many
other systems it is only `/usr/bin:/bin`.) `backup.sh` must bring everything it needs itself.

## Done when
- `/backup/restic` is a restic repository that opens with the password in `/root/.restic-password`.
- `/root/.restic-password` belongs to root, and nobody else can read it (mode `600`).
- cron runs `/usr/local/bin/backup.sh` as root every day at 02:30 (root's crontab, `/etc/crontab`
  or a file in `/etc/cron.d`). Only the last two have a user field before the command.
- Run like a cron job with the smallest environment a cron gives
  (`env -i HOME=/root LOGNAME=root SHELL=/bin/sh PATH=/usr/bin:/bin`, no input), `backup.sh` exits
  with 0 and adds a new snapshot to `/backup/restic`. To test this, the check puts a small file in
  `/srv/appdata`, runs your script on a **copy** of the repository, restores the file from the new
  snapshot and compares the bytes. Your real repository and its snapshots are not changed by the
  check.
- During that run, `backup.sh` runs `restic forget` with `--keep-daily 7 --keep-weekly 4` (not a
  `--dry-run`), and the repository is pruned (`--prune`, or a separate `restic prune`), each with
  exit code 0. The check records the restic commands your script really runs and their exit codes.
- When the repository can't be used (the check hides it from the script for one more run),
  `backup.sh` exits with a code other than 0.
- `/srv/appdata/contracts/2025-annual.pdf` is the newest version from the old backups (the check
  compares its SHA-256).

## Commands you'll use
`sudo apt install restic`, `restic init`, `restic backup`, `restic snapshots`, `restic find`,
`restic ls`, `restic restore --target --include`, `restic forget`, `--password-file`, `-r`,
`chmod 600`, `sudo crontab -e`, `sudo crontab -l`, `env -i`, `echo $?`, `sha256sum`.
