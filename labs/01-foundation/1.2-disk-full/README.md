# The disk is full

It's Monday morning. The app on `lab1` stopped writing logs over the weekend, and the on-call
message says only: **"/data is 100% full"**. `/data` is a separate data disk, so the rest of the
machine still works, and you can take your time.

Your job: find out what is eating the space and free it **safely**.

## Your task
1. Find what fills `/data`. Look everywhere, hidden folders included.
2. Delete what is safe to delete so that `/data` is **less than 60% full**.
3. Don't delete what the business needs:
   - `/data/app/logs/app.log` is the app's current log. Keep it, unchanged.
   - `/data/uploads/` holds customer files. Keep all of them.
   - Old rotated logs (`app.log.1`, `app.log.2`, …) may be deleted, but you don't have to.

`/data` belongs to `root`, so deleting there needs `sudo` (for example `sudo rm …`). Look before you
delete: `rm` has no undo.

## Done when
- `/data` is still mounted and less than 60% full.
- The file that ate the space is gone.
- `app.log` and every file in `/data/uploads/` are still there, unchanged.

## Commands you'll use
`df -h`, `du -sh`, `ls -la`, `find -size`, `sort -h`, `sudo rm`.
