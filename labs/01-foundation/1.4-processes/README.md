# Runaway processes

Users say `lab1` is "slow". Something is burning the CPU. At the same time, someone wants to
rotate the file `/var/tmp/locked.dat`, but it's still open, and they want to know which process has
it.

## Your task
1. Find the process that uses the most CPU. Write its **PID** (just the number) into
   `~/answers/cruncher.pid`, **then** stop it.
2. Find the process that has `/var/tmp/locked.dat` open. Write its PID into
   `~/answers/holder.pid`. **Don't stop this one**: it's an important service.

Some processes belong to `root`, so `kill` may need `sudo`.

If you restart the VM during this lab, the processes start over with new PIDs: click **Reset** to
begin again.

## Done when
- `cruncher.pid` holds the PID of the CPU hog, and that process is gone.
- `holder.pid` holds the PID of the process that has `/var/tmp/locked.dat` open, and it is still
  running.

## Commands you'll use
`top` (press `q` to quit), `ps aux --sort=-%cpu`, `pgrep`, `kill`, `lsof`, `fuser`.
