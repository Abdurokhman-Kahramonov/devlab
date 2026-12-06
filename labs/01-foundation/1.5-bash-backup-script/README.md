# Write a backup script

Backups by hand get forgotten. Write a small, careful bash script that other people (and cron) can
run safely.

## Your task
Create `~/backup.sh` and make it executable. It takes two arguments:

```
~/backup.sh SOURCE_DIR DEST_DIR
```

It must:
1. Exit with code **1** and print a usage line **to stderr** when it doesn't get exactly two
   arguments.
2. Exit with code **2** and print an error **to stderr** when `SOURCE_DIR` is not a directory.
3. Create `DEST_DIR` if it doesn't exist.
4. Create `DEST_DIR/backup-YYYYmmdd-HHMMSS.tar.gz` (for example `backup-20261207-142501.tar.gz`)
   containing the files of `SOURCE_DIR`.
5. Print the **full path** of the archive to stdout (and nothing else), and exit with code **0**.

There is sample data in `~/data` to try it on: `~/backup.sh ~/data ~/backups`.

## Done when
The check runs your script as `learner` with wrong arguments, a missing source folder, and a real
backup into a new folder, and expects the behaviour above.

## Commands you'll use
`nano` or `vim`, `chmod +x`, `$#`, `$1`, `[ -d … ]`, `mkdir -p`, `date +%Y%m%d-%H%M%S`,
`tar -czf`, `echo … >&2`, `exit`, `echo $?`.
