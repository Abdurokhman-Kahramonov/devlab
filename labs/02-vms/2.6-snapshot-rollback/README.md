# Snapshot before a risky change

Tonight the order app on `web1` gets its big upgrade to 2.0. The vendor's upgrade tool rewrites all
the data in place, and the last time someone ran an upgrade like this, it took two days to clean
up. This time you take a **snapshot** first, so that if the upgrade goes wrong you can be back
where you started in a minute.

On `web1`:

- The app's data is in `/srv/app`. That folder is a separate disk managed by **LVM** (Logical
  Volume Manager): the **volume group** `vgdata` (a pool of disk space) holds the **logical
  volume** `app` (a virtual disk cut from that pool), mounted at `/srv/app`. `vgdata` has free
  space left for a snapshot.
- `sudo upgrade-app` runs the upgrade.
- `app-selfcheck` checks the app's data, the way the app does when it starts.

An LVM **snapshot** is a second logical volume that keeps the original's content of that moment,
while the original goes on changing. Merging it back (`lvconvert --merge`) turns the original into
that moment again.

(Behind `vgdata` there is a file pretending to be a disk; `devlab-vgdata-disk.service` attaches it
at every boot. Leave it alone. It means `vgdata` and `/srv/app` come back by themselves after a
restart.)

## Your task
1. Take an LVM snapshot of `vgdata/app` named `before-upgrade`, big enough for the changes the
   upgrade makes (100 MB is plenty).
2. Run `sudo upgrade-app`. Then run `app-selfcheck` and see what the upgrade did.
3. Roll back: merge the snapshot into `vgdata/app`, so `/srv/app` is exactly what it was before
   the upgrade, and have `/srv/app` mounted from `vgdata/app` again.

Don't copy files back by hand: the point is the snapshot.

## Done when
- `upgrade-app` ran on `vgdata/app` (mounted at `/srv/app`) while a snapshot of it existed. (Each
  time `upgrade-app` starts, it writes the mounted device and the output of `lvs` into a log that
  devlab reads.)
- `/srv/app` is mounted from `vgdata/app`.
- Every file in `/srv/app` has its content from before the upgrade, and nothing the upgrade added
  is left.
- `app-selfcheck` passes.
- The snapshot was merged: `vgdata` has no snapshot of `app` left, and no merge is waiting.
- The files in `/srv/app` are the originals that the merge brought back, not copies: the check
  compares each file's inode number and change time (two things a copy can't keep) with the ones
  from before the upgrade.

## Commands you'll use
`lsblk`, `sudo pvs`, `sudo vgs`, `sudo lvs`, `sudo lvcreate --snapshot`, `findmnt`, `df -h`,
`sudo umount`, `sudo lvconvert --merge`, `sudo mount`, `app-selfcheck`.
