Before a risky change (an upgrade, a data migration, a big config edit), experienced admins take a
**snapshot**: a saved moment of a disk that they can go back to in a minute. Cloud providers offer
disk snapshots in their consoles, and devlab's own **Reset** button restores a snapshot of the whole
lab machine. In this lesson you do the same one level down, inside the server, with **LVM**, on a
practice volume.

Press **Run it** to try each command in the terminal on the right.

## Disks, volume groups, volumes

LVM (Logical Volume Manager) sits between real disks and file systems, in three layers:

| Layer | What it does |
|---|---|
| physical volume (PV) | A disk (or part of one) that LVM may use |
| volume group (VG) | A pool of space made of one or more PVs |
| logical volume (LV) | A virtual disk cut from a VG; it gets a file system and is mounted |

Ubuntu Server installs use LVM by default, because it lets you grow volumes and take snapshots
without touching the hardware. `lsblk` shows the block devices (disks) as a tree:

```run
lsblk
```

On this machine, a file pretends to be the second disk (a **loop device**, `loop…`), and below it
are the volumes of the volume group `vgdata`. One command per layer:

```run
sudo pvs
```

```run
sudo vgs
```

`VFree` is the space in `vgdata` that no volume uses yet: room for snapshots.

```run
sudo lvs
```

The volume `app` is the app's data. `findmnt` shows which device is mounted on a folder:

```run
findmnt /srv/app
```

`/dev/mapper/vgdata-app` is the same thing as `/dev/vgdata/app` (two names for one device).

## A practice volume

Make a small volume of your own in `vgdata`: `-n` its name, `-L` its size, `-y` answers yes if LVM
asks whether to wipe an old signature:

```run
sudo lvcreate -y -n practice -L 40M vgdata
```

A new volume is an empty disk. Give it a file system and mount it:

```run
sudo mkfs.ext4 -q /dev/vgdata/practice
```

```run
sudo mkdir -p /mnt/practice
```

```run
sudo mount /dev/vgdata/practice /mnt/practice
```

```run
echo 'version 1: all good' | sudo tee /mnt/practice/note.txt
```

```run
df -h /mnt/practice
```

## Take a snapshot

```run
sudo lvcreate --snapshot --name practice-snap --size 20M vgdata/practice
```

A snapshot doesn't copy the volume. It starts empty, and each time a block of the original is about
to be overwritten, LVM first copies the old block into the snapshot (**copy-on-write**). So the
snapshot's size is room for **changes**, not for all the data.

```run
sudo lvs vgdata
```

`practice-snap` has `practice` as its **Origin**, and `Data%` shows how much of its room the
changes use so far. If it reaches 100%, the snapshot becomes **invalid** and is useless, so size it
for everything the change might write.

```quiz
A 200 MB volume gets a snapshot with `--size 50M`. What does the 50 MB hold?
- [x] The old content of blocks that change after the snapshot
- [ ] A compressed copy of the whole volume
- [ ] The newest 50 MB of files
```

## Break something

Now the "risky change": the note gets overwritten, and some junk is written:

```run
echo 'version 2: BROKEN' | sudo tee /mnt/practice/note.txt
```

```run
sudo dd if=/dev/urandom of=/mnt/practice/junk bs=1M count=5 status=none conv=fsync
```

```run
sudo lvs vgdata
```

`Data%` of the snapshot went up: it now holds the old blocks.

## Roll back: merge

`lvconvert --merge` turns the origin back into the snapshot's moment, then removes the snapshot.
The origin must not be in use during the merge, so unmount it first:

```run
sudo umount /mnt/practice
```

```run
sudo lvconvert --merge vgdata/practice-snap
```

```run
sudo lvs vgdata
```

`practice-snap` is gone: it was merged into `practice`. Mount it again and look:

```run
sudo mount /dev/vgdata/practice /mnt/practice
```

```run
cat /mnt/practice/note.txt
```

```run
ls /mnt/practice
```

Version 1, and no `junk`: the whole volume is back where it was, block by block. The files are not
copies: they are the very same files as before (same inode numbers, same change times).

If you run `lvconvert --merge` while the origin is **mounted**, LVM prints "Delaying merge since
origin is open" and the old (broken) data stays visible. The merge then starts the next time the
volume is **activated**: unmount it, `sudo lvchange -an VG/LV` (deactivate), `sudo lvchange -ay
VG/LV` (activate; the merge starts), mount it again. A reboot does it too.

```quiz
You ran `lvconvert --merge` while the volume was mounted. What do you see in the folder?
- [x] Still the changed data, until the volume is activated again
- [ ] The rolled-back data, at once
- [ ] An empty folder
```

## Mounts that survive a reboot

`/etc/fstab` lists what is mounted at boot. `/srv/app` has a line there:

```run
grep /srv/app /etc/fstab
```

Because of that line, `sudo mount /srv/app` is enough to mount it again (mount looks the device up
in fstab). `umount` fails with "target is busy" while something uses the folder, for example a
shell whose current folder is inside it: `cd ~` first.

## Clean up

Remove the practice volume, so `vgdata` has its free space back for the task:

```run
sudo umount /mnt/practice
```

```run
sudo lvremove -y vgdata/practice
```

```run
sudo rmdir /mnt/practice
```

```run
sudo lvs vgdata
```

## You're ready

| Command | What it does |
|---|---|
| `sudo pvs` / `sudo vgs` / `sudo lvs` | Lists physical volumes / volume groups (with free space) / logical volumes |
| `sudo lvcreate --snapshot --name NAME --size SIZE VG/LV` | Takes a snapshot of a volume |
| `findmnt FOLDER` | Shows which device is mounted on a folder |
| `sudo umount FOLDER` | Unmounts (step out of the folder first) |
| `sudo lvconvert --merge VG/SNAPSHOT` | Rolls the origin back to the snapshot and removes it |
| `sudo mount FOLDER` | Mounts a folder listed in `/etc/fstab` |
| `sudo lvchange -an VG/LV` / `-ay` | Deactivates / activates a volume (starts a delayed merge) |

Press **Go to practice**.
