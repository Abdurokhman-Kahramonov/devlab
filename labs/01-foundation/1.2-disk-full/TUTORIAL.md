A full disk is one of the most common problems on a server: programs can't write, logs stop, and
things break in strange ways. In this lesson you learn how to see **how full** a disk is, find
**what** takes the space, and delete things **safely**.

Press **Run it** to try each command in the terminal on the right.

## Disks and `df`

A Linux machine can have several disks. Each one is attached ("**mounted**") to a folder, and
everything under that folder lives on that disk. The main disk is mounted at `/`.

`df` (**d**isk **f**ree) shows every disk, how big it is, and how full. `-h` makes the numbers
**h**uman-friendly (`12G` instead of `12582912`):

```run
df -h
```

Give it a folder to see only the disk that folder lives on:

```run
df -h /
```

The `Use%` column is the one to watch. At 100% nothing more fits.

```quiz
What does `df -h /` tell you?
- [x] How big and how full the disk behind `/` is
- [ ] How big each file in `/` is
- [ ] Which files were deleted recently
```

## How big is a folder? `du`

`df` says **that** a disk is full. `du` (**d**isk **u**sage) says **what** fills it.

`du -sh FOLDER` prints one number: the total size of the folder (`-s` = **s**ummary, `-h` =
human-friendly). Some folders belong to `root`, the **administrator user** (not to be confused with
the root folder `/`). To look inside them, put `sudo` in front: it runs the command as `root`.

```run
sudo du -sh /var/log
```

With `*` you get one line per item inside a folder, so you can compare them:

```run
sudo du -sh /var/*
```

The biggest one is where you look next. Then repeat one level deeper: that's how you **zoom in**.

```quiz
`df` says a disk is full. Which command helps you find out what fills it?
- [x] `du -sh` on the folders of that disk
- [ ] `df -h` again, a bit later
- [ ] `pwd`
```

## Hidden files

Names that start with a dot, like `.bashrc` or `.cache`, are **hidden**. Plain `ls` doesn't show
them; `ls -a` (**a**ll) does:

```run
ls ~
```

```run
ls -a ~
```

Careful: the `*` you used with `du` **also skips** hidden names. See the difference:

```run
echo ~/*
```

```run
echo ~/.*
```

So when you hunt for space, don't forget hidden folders. `ls -la FOLDER` **shows** them (a folder
is always listed as about `4.0K` there, whatever is inside it). To **measure** them, use `du` on the
hidden names too.

```quiz
`sudo du -sh /srv/*` shows nothing big, but the disk is still full. What might you have missed?
- [x] Hidden folders, whose names start with a dot
- [ ] Nothing: `*` always matches every name
- [ ] Files bigger than 1 GB, which `du` can't measure
```

## Let the computer sort: `|`, `sort` and `tail`

The `|` sign (a **pipe**) sends what one command prints into the next command, like a conveyor belt.

`du -ah` lists **a**ll files and folders with sizes. `sort -h` sorts those human sizes (so `2M` comes
after `900K`), and `tail -n 5` keeps only the last 5 lines, which are the biggest:

```run
sudo du -ah /var/log | sort -h | tail -n 5
```

`find` can do it too, with a size filter. `-exec ls -lh {} \;` runs `ls -lh` on each file it finds,
so you see the sizes: `{}` stands for "the file found", and `\;` marks the end of that command.

```run
sudo find /usr -type f -size +20M -exec ls -lh {} \;
```

```quiz
What does the `|` in `du -ah /var | sort -h` do?
- [x] Sends the output of `du` into `sort`
- [ ] Runs both commands at the same time, separately
- [ ] Saves the output into a file named `sort`
```

## Deleting safely: `rm`

`rm` (**r**e**m**ove) deletes a file. There is **no recycle bin and no undo**, so look before you
delete, and delete only what you are sure about.

Let's make a 50 MB practice file, look at it, and delete it:

```run
fallocate -l 50M ~/junk.bin
```

```run
ls -lh ~/junk.bin
```

```run
rm ~/junk.bin
```

```run
ls -lh ~/junk.bin
```

The last command says `No such file or directory`: it's gone. For files owned by `root` you would
write `sudo rm FILE`.

Before deleting on a real server, ask: is this file **in use** (like an app's current log)? Is it
**needed** (like customer data)? Old copies, caches and old backups are usually the safe ones.

```quiz
You deleted the wrong file with `rm`. What can you do?
- [x] Nothing in the shell: `rm` has no undo, so restore it from a backup
- [ ] Find it in the recycle bin
- [ ] Run `rm` again to bring it back
```

## You're ready

| Command | What it does |
|---|---|
| `df -h FOLDER` | How big and how full the disk behind FOLDER is |
| `sudo du -sh FOLDER/*` | Size of each item in FOLDER (hidden ones skipped!) |
| `ls -la FOLDER` | Everything in FOLDER, hidden items included |
| `du -ah X \| sort -h \| tail -n 10` | The 10 biggest files and folders under X |
| `find X -type f -size +100M` | Files bigger than 100 MB |
| `sudo rm FILE` | Deletes a root-owned file, forever |

The plan for the task: `df` to see the problem, `du` and `find` to zoom in, think, then `rm`, then
`df` again to check. Press **Go to practice**.
