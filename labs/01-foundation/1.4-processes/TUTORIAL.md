Every running program is a **process**. When a machine feels slow, or a file is "busy", the answer
is usually one process doing too much. In this lesson you learn to list processes, find the busy
one, stop it, and find out who has a file open.

Press **Run it** to try each command in the terminal on the right.

## What is a process?

When you start a program, Linux creates a **process** for it and gives it a number, the **PID**
(**p**rocess **ID**). The same program started twice is two processes with two PIDs.

`ps` (**p**rocess **s**tatus) lists processes. `ps aux` shows **all** of them, from every user:

```run
ps aux | head -n 5
```

(`| head -n 5` keeps the first 5 lines, so the screen doesn't overflow.) The columns you need:

- `USER`: who runs it
- `PID`: its number
- `%CPU` and `%MEM`: how much processor and memory it uses
- `COMMAND`: what program it is

```quiz
What is a PID?
- [x] The number Linux gives a running process
- [ ] The name of a program file
- [ ] A user's password ID
```

## Who is busiest? `top` and `ps --sort`

`top` is a live view of processes, **busiest first**, updated every few seconds. It fills the whole
terminal. Look at the first rows, then press **`q`** to quit:

```run
top
```

Don't forget the `q`! The same list as plain text, without the live view: `--sort=-%cpu` sorts by
CPU, highest first (the `-` means "biggest first"):

```run
ps aux --sort=-%cpu | head -n 5
```

```quiz
How do you get out of `top`?
- [x] Press `q`
- [ ] Close the browser tab
- [ ] Type `exit` and press Enter
```

## Your own practice process

Let's start a harmless process to play with. `sleep 777` waits 777 seconds and does nothing else.
The `&` at the end runs it **in the background**, so you get your prompt back at once:

```run
sleep 777 &
```

The shell answers with something like `[1] 4321`: `[1]` is the shell's own job number, and `4321`
is the **PID**.

You can also look a PID up. `pgrep NAME` finds processes by program name; `-x` means the name must
match **exactly** (so `sleep` doesn't also match `sleepy`). Other programs may run `sleep` too, so
here we search the **f**ull command line with `-f` instead, which only matches ours:

```run
pgrep -f "sleep 777"
```

`-a` adds the full command line to each PID, handy when several match:

```run
pgrep -a sleep
```

You may see more than one `sleep` here: programs on this machine use it too. That's why checking the
command line (or the user, in the `ps` list) before you stop something matters.

```quiz
What does the `&` at the end of `sleep 777 &` do?
- [x] Runs the command in the background and gives you the prompt back
- [ ] Runs it as root
- [ ] Runs it twice
```

## Stopping a process: `kill`

`kill PID` politely asks a process to stop. It's called `kill`, but it really sends a **signal**;
the default one means "please finish". Here we take the PID from `pgrep` with `$( … )`, which puts
a command's output in place:

```run
kill $(pgrep -f "sleep 777")
```

```run
pgrep -f "sleep 777"
```

Nothing printed: the process is gone. (The shell may also say `[1]+ Terminated`: that's it
reporting that its background job ended.) Two more things to know:

- A process owned by **another user** (for example `root`) can only be stopped with `sudo kill PID`.
  Without `sudo` you get `Operation not permitted`.
- If a process ignores the polite request, `kill -9 PID` stops it by force. Use that only as a last
  resort: the program gets no chance to clean up.

When you need to **write down** a PID, do it **before** you kill the process. Afterwards it's gone,
and so is its PID. You already know how to write text into a file from lab 1.1: `echo 4321 > FILE`.

```quiz
A process belongs to `root`. How do you stop it?
- [x] `sudo kill PID`
- [ ] `kill PID`, because any user can stop any process
- [ ] `rm PID`
```

## Who has this file open? `lsof`

Programs **open** files to read or write them. Sometimes you need to know which process holds a
file. Let's make one: this `sleep` keeps `/etc/hostname` open as its input (`<` feeds a file into a
command):

```run
sleep 888 < /etc/hostname &
```

`lsof FILE` (**l**i**s**t **o**pen **f**iles) shows every process that has that file open, with its
PID:

```run
lsof /etc/hostname
```

For processes of other users, put `sudo` in front. Two handy variants:

- `lsof -t FILE` prints **only** the PIDs.
- `fuser FILE` is another tool that answers the same question.

```run
sudo fuser /etc/hostname
```

Clean up the practice process:

```run
kill $(pgrep -f "sleep 888")
```

```quiz
Which command shows the process that has `/var/log/app.log` open?
- [x] `sudo lsof /var/log/app.log`
- [ ] `ps /var/log/app.log`
- [ ] `top /var/log/app.log`
```

## You're ready

| Command | What it does |
|---|---|
| `top` (then `q`) | Live list of processes, busiest first |
| `ps aux --sort=-%cpu \| head -n 5` | The 5 busiest processes, as text |
| `pgrep -x NAME`, `pgrep -f TEXT` | PIDs by exact name, or by text in the command line |
| `echo 4321 > FILE` | Writes a number into a file |
| `kill PID` / `sudo kill PID` | Asks a process to stop (another user's: with sudo) |
| `sudo lsof FILE`, `sudo lsof -t FILE` | Who has FILE open (`-t`: PIDs only) |
| `sudo fuser FILE` | The same, another way |

Remember: write the PID down **first**, then stop the process. Press **Go to practice**.
