Welcome! In this lesson you learn the handful of commands you need to move around a Linux machine.

Read one step at a time. When you see a **Run it** button, press it: the command is typed into the
terminal on the right, and you see what it does. Nothing can break your computer here, because
everything happens on a throwaway lab machine (click **Start** at the bottom if it isn't running yet).

## The terminal and the shell

The black box on the right is a **terminal**: a window where you type commands instead of clicking.

The program that reads your command and runs it is called the **shell**. Here it is `bash`, the most
common one.

Before each command the shell shows a **prompt**, like this:

```
learner@lab1:~$
```

- `learner` is **who** you are (your user name).
- `lab1` is the **machine** you are on.
- `~` is the **folder** you are in (more on that soon).
- `$` means "I'm ready, type something".

Try your first command. `whoami` simply prints your user name:

```run
whoami
```

```quiz
In the prompt `learner@lab1:~$`, what is `lab1`?
- [x] The name of the machine
- [ ] Your user name
- [ ] The folder you are in
> The part after `@` is the machine. Handy when you work on several machines at once.
```

## Where am I? `pwd`

Files on Linux live in **folders** (also called directories), and folders sit inside other folders,
like a tree. At the very top is the **root** folder, written as a single `/`.

You are always "standing" in one folder. `pwd` (**p**rint **w**orking **d**irectory) tells you which:

```run
pwd
```

You should see `/home/learner`. That is your **home folder**, your own space on this machine. The
shell has a short name for it: `~` (tilde). So `~/notes` means `/home/learner/notes`.

A path that starts with `/` is a **full path**: it says how to get there from the very top, so it
works from anywhere.

```quiz
What does `~` stand for?
- [x] Your home folder, `/home/learner`
- [ ] The top folder, `/`
- [ ] The folder you were in before
```

## What's in here? `ls`

`ls` (**l**i**s**t) shows what is inside a folder. Give it a folder to look into another place
without going there. Here is everything at the top of the tree:

```run
ls /
```

Commands can take **options** that start with `-`. `ls -l` gives the **l**ong list, one line per
item, with more details:

```run
ls -l /var/log
```

Read a long line from the right: the **name**, the date it changed, the **size** in bytes, the owner,
and on the left the permissions. A line starting with `d` is a folder; one starting with `-` is a file.

```quiz
You want to see what is inside `/etc` without leaving your current folder. What do you type?
- [x] `ls /etc`
- [ ] `pwd /etc`
- [ ] `ls -l`
> `ls` followed by a folder lists that folder. Plain `ls -l` lists the folder you are in.
```

## Moving around: `cd`

`cd` (**c**hange **d**irectory) moves you into another folder. Watch the prompt change:

```run
cd /var/log
```

```run
pwd
```

Two shortcuts you will use all the time:

- `cd ..` goes **up** one level (`..` means "the folder above").
- `cd` on its own takes you **home**, wherever you are.

```run
cd ..
```

```run
cd
```

Tip: type the first letters of a name and press the **Tab** key. The shell finishes the name for you,
and you avoid typos.

```quiz
You are in `/var/log` and type `cd ..`. Where are you now?
- [x] `/var`
- [ ] `/`
- [ ] `/home/learner`
```

## Making folders: `mkdir`

`mkdir` (**m**a**k**e **dir**ectory) creates a folder. Two tricks make it much more useful:

- `-p` creates the **whole path** at once, including any missing parent folders, and doesn't
  complain if the folder already exists.
- Braces `{a,b,c}` are expanded by the shell into several names, so one command makes several
  folders.

This makes a `playground` folder in your home with three folders inside:

```run
mkdir -p ~/playground/{red,green,blue}
```

```run
ls ~/playground
```

```quiz
Why use `mkdir -p ~/a/b/c` instead of `mkdir ~/a/b/c`?
- [x] `-p` also creates `a` and `b` if they don't exist yet
- [ ] `-p` makes the folder private
- [ ] `-p` prints the new folder's path
> Without `-p`, `mkdir` fails when a parent folder is missing.
```

## Writing into a file: `echo` and `>`

`echo` prints whatever you give it:

```run
echo Hello there
```

The `>` sign **sends** a command's output into a file instead of the screen. The file is created if
needed, and **replaced** if it already exists. `cat` then shows what is inside a file:

```run
echo 'Shopping list' > ~/playground/notes.txt
```

```run
cat ~/playground/notes.txt
```

Put text in **single quotes** when it has spaces or special signs. A `#` is a good example: without
quotes the shell treats `#` and everything after it as a comment and ignores it.

```quiz
You run `echo hi > a.txt` twice. What is in `a.txt`?
- [x] One line: `hi`
- [ ] Two lines: `hi` and `hi`
- [ ] Nothing, the second command fails
> `>` replaces the file each time. (`>>` would add a line at the end instead.)
```

## Copying files: `cp`

`cp` (**c**o**p**y) takes two things: what to copy, and where to put it. If the second one is a
folder, the copy keeps its name and lands inside that folder:

```run
cp /etc/hostname ~/playground/red/
```

```run
ls ~/playground/red
```

The original stays where it was; you now have an exact copy too.

## Finding files: `find`

Opening folders one by one is slow. `find` searches a folder **and everything below it**.

Find by **name** (the name must match exactly, and capitals matter: `Notes` is not `notes`):

```run
find /etc -name hostname
```

You may see lines like `Permission denied`. Those are folders your user isn't allowed to open; you
can ignore them.

Find by **size**: `-type f` means "files only", and `-size +3M` means "bigger than 3 MB" (`-3M` would
mean smaller; `k` is kilobytes, `G` gigabytes):

```run
find /usr/share -type f -size +3M
```

Like any command, `find` prints its results on the screen, so `>` can save them into a file.

```quiz
Which command lists the files bigger than 2 MB under `/data`?
- [x] `find /data -type f -size +2M`
- [ ] `find /data -type f -size -2M`
- [ ] `find /data -name 2M`
```

## You're ready

Here is everything you just used:

| Command | What it does |
|---|---|
| `pwd` | Shows the folder you are in |
| `ls`, `ls -l` | Lists a folder (long list with details) |
| `cd folder`, `cd ..`, `cd` | Moves into a folder, up one level, home |
| `mkdir -p a/b/{c,d}` | Creates folders, parents included |
| `echo 'text' > file` | Writes text into a file (replacing it) |
| `cat file` | Shows a file |
| `cp file folder/` | Copies a file into a folder |
| `find folder -name x` | Finds by exact name |
| `find folder -type f -size +5M` | Finds files bigger than 5 MB |

Press **Go to practice** and try the task with these commands. If you get stuck, the hints are there.
