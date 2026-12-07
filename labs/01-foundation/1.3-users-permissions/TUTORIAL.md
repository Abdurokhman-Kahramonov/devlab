Linux is built for many people sharing one machine. In this lesson you learn how it knows **who**
you are, how **groups** let people share, and how **permissions** decide who may read, change or
open each file and folder.

Press **Run it** to try each command in the terminal on the right.

## Users and groups

Every person (and many programs) has a **user** account. Users can be members of **groups**, and a
group is just a named list of users: give the group access, and every member gets it.

`id` shows who you are and which groups you belong to:

```run
id
```

You see your user (`uid`, a number and a name), your main group (`gid`), and all your groups. Ask about anyone by
adding their name:

```run
id root
```

Accounts are listed in `/etc/passwd`, groups in `/etc/group`. `getent` looks one up:

```run
getent group sudo
```

The last part lists the members. Members of `sudo` may run commands as the administrator.

```quiz
Why put users into a group?
- [x] To give several people the same access in one go
- [ ] To make their passwords stronger
- [ ] To make the users' files smaller
```

## Creating groups and users

Making accounts changes the system, so it needs `sudo`. Let's create a practice group and a
practice user named `dave`.

`groupadd` creates a group:

```run
sudo groupadd musicians
```

`useradd` creates a user. Its options do several jobs at once:

- `-m` **m**akes the home folder (`/home/dave`)
- `-s /bin/bash` sets the **s**hell, the program that runs when the user logs in
- `-G musicians` adds the user to that **G**roup

```run
sudo useradd -m -s /bin/bash -G musicians dave
```

If you see `already exists`, you ran this before: that's fine, it's there.

```run
id dave
```

To add someone who **already exists** to a group, use `usermod -aG GROUP USER`. The `-a` means
"**a**dd": without it, the user is removed from every other group!

```quiz
Which option of `useradd` creates the user's home folder?
- [x] `-m`
- [ ] `-s`
- [ ] `-G`
```

## Reading permissions: `ls -l`

`ls -l` starts each line with 10 characters, like `drwxr-x---`. Here is your home folder's:

```run
ls -ld ~
```

(`-d` shows the folder itself, not what's inside.) Read it in pieces:

| `d` | `rwx` | `r-x` | `---` |
|---|---|---|---|
| a folder (`-` = a file) | the **owner** | the **group** | **everyone else** |

Each group of three is `r` **r**ead, `w` **w**rite, `x` e**x**ecute. A `-` means "not allowed".
For a **folder**, `r` lets you list it, `w` lets you create and delete files in it, and `x` lets you
go into it.

After the letters, `ls -l` shows the **owner** and the **group** of the item.

```quiz
A folder shows `drwxr-x---`. What can someone who is neither the owner nor in the group do?
- [x] Nothing at all
- [ ] List it, but not change it
- [ ] Everything the owner can do
> The last three characters are for everyone else, and `---` means no access.
```

## Changing owner and permissions: `chown` and `chmod`

Let's make a folder for the band:

```run
sudo mkdir -p /srv/band
```

`chown OWNER:GROUP` (**ch**ange **own**er) sets who owns it:

```run
sudo chown root:musicians /srv/band
```

`chmod` (**ch**ange **mod**e) sets the permissions (the **mode** is the set of permission bits). The quick way uses numbers: add up `r` = 4,
`w` = 2, `x` = 1 for each of owner, group and everyone else:

- `7` = 4 + 2 + 1 = `rwx` (everything)
- `5` = 4 + 1 = `r-x` (look, but don't change)
- `0` = `---` (nothing)

So `775` means: owner and group everything, everyone else may look:

```run
sudo chmod 775 /srv/band
```

```run
ls -ld /srv/band
```

```quiz
What does `chmod 750` give the group?
- [x] `r-x`: read and enter, but not write
- [ ] `rwx`: everything
- [ ] Nothing
> The middle digit is the group: 5 = 4 (read) + 1 (enter).
```

## Sharing a folder: the setgid bit

When someone creates a file, it gets **their own** main group. In a shared folder that's annoying:
the others in the group may not be able to change it.

The **setgid** bit fixes that: on a folder, it makes every new file inside belong to the **folder's
group**. In numbers it's an extra `2` in front: `2775` = setgid + `775`.

```run
sudo chmod 2775 /srv/band
```

```run
ls -ld /srv/band
```

The `x` of the group became an `s`: that's setgid. Now let `dave` create a file (`sudo -u dave` runs a
command as `dave`) and look at its group:

```run
sudo -u dave touch /srv/band/song.txt
```

```run
ls -l /srv/band
```

The file belongs to the group `musicians`, not `dave`. `stat` shows all of this in detail, including
the mode as a number:

```run
stat /srv/band
```

```quiz
What does the setgid bit do on a folder?
- [x] New files inside it get the folder's group
- [ ] Only the group may delete the folder
- [ ] The folder becomes hidden
```

## You're ready

| Command | What it does |
|---|---|
| `id USER` | Shows a user's groups |
| `sudo groupadd NAME` | Creates a group |
| `sudo useradd -m -s /bin/bash -G GROUP NAME` | Creates a user with a home, bash, and a group |
| `sudo usermod -aG GROUP USER` | Adds an existing user to a group |
| `ls -ld FOLDER` | Shows a folder's permissions, owner and group |
| `sudo chown OWNER:GROUP PATH` | Changes owner and group |
| `sudo chmod 2775 PATH` | setgid + owner and group everything, others look only |
| `sudo -u USER COMMAND` | Runs a command as another user, handy for testing |

`dave`, `musicians` and `/srv/band` were just for practice; you can leave them. Press **Go to
practice**.
