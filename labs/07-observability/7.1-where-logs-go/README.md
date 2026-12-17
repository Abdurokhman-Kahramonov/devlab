# Find out where the logs go

Monday morning at **Acme Tea Co.** Three programs had a bad night, and each runs in a different way:

| Program | Runs as | What people see |
|---|---|---|
| `stock-sync` | a systemd service | it has failed; the stock numbers are from Friday |
| `price-feed` | a Docker container | it has stopped |
| `mailer` | a pod in the namespace `mail` | it restarts again and again |

Each of them wrote down why, but each in another place. Nobody has looked yet. There is a second
worry: nobody ever set a limit for these logs, and a full disk is the next bad night.

## Your task
1. Find the **reason** for each program in its own log, and write it to `~/answers/reasons.txt`, three
   lines like these:

   ```
   stock-sync=LINE
   price-feed=HOST
   mailer=SETTING
   ```

   - `LINE`: the **number of the line** in the suppliers' list that `stock-sync` can't read;
   - `HOST`: the **host name** that `price-feed` couldn't reach;
   - `SETTING`: the **name of the setting** that `mailer` misses.

   You don't have to repair the programs: your colleagues will, with your answers.
2. Limit the **journal** of this VM to **500 MB**, so that it stays limited after a restart.
3. Limit the logs of **every new container** in Docker: no container may keep more than **50 MB** of
   logs in total.

Read before you repair anything: a removed container takes its log with it, and Kubernetes keeps only
the run before the current one.

## Done when
- `~/answers/reasons.txt` has the three right answers.
- The journal's limit is 500 MB or less (but at least 100 MB) and in effect.
- The journal still has the lines of `stock-sync` from last night. Don't delete logs to save space.
- A new container gets a log of at most 50 MB, without any option for `docker run`.
- Docker and the cluster run.

## Commands you'll use
`systemctl status`, `journalctl -u`, `docker ps -a`, `docker logs`, `kubectl get pods -n`,
`kubectl logs --previous`, `grep`, `nano`, `sudo systemctl restart`.
