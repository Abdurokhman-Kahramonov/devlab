A **script** is a text file full of commands that the shell runs one after another. Write it once,
and anyone (or a timer like `cron`) can run it again and again. In this lesson you build the pieces
a careful script needs: arguments, checks, error messages and exit codes.

Press **Run it** to try each command in the terminal on the right.

## Your first script

A script starts with a **shebang** line, `#!/usr/bin/env bash`. It tells Linux which program should
run the file. Let's write a tiny script with `echo` and `>`. Single quotes keep the text exactly as
written:

```run
echo '#!/usr/bin/env bash' > ~/hello.sh
```

`>>` **adds** a line at the end (one `>` would replace the file):

```run
echo 'echo "Hello, $1!"' >> ~/hello.sh
```

```run
cat ~/hello.sh
```

A new file is not allowed to run yet. `chmod +x` makes it e**x**ecutable:

```run
chmod +x ~/hello.sh
```

Now run it, giving it one word:

```run
~/hello.sh World
```

For longer scripts, use an editor: `nano ~/file.sh` opens one in the terminal. Type normally, save
with **Ctrl+O** then **Enter**, and leave with **Ctrl+X**.

```quiz
You created `~/tool.sh`, but running it says "Permission denied". What's missing?
- [x] `chmod +x ~/tool.sh`, to make it executable
- [ ] `sudo` in front of every line
- [ ] The file needs to end in `.exe`
```

## Arguments: `$1`, `$2` and `$#`

The words you type after a script's name are its **arguments**. Inside the script:

- `$1` is the first argument, `$2` the second, and so on
- `$#` is **how many** arguments there are

Let's write a script that shows them. `printf` with `\n` writes several lines at once:

```run
printf '#!/usr/bin/env bash\necho "You gave $# arguments"\necho "First: $1, second: $2"\n' > ~/args.sh
```

```run
chmod +x ~/args.sh
```

```run
~/args.sh apple banana
```

```run
~/args.sh
```

With no arguments, `$#` is 0 and `$1` is empty. A careful script checks that **before** it does any
work.

```quiz
You run `./copy.sh a b c`. What is `$#`?
- [x] 3
- [ ] 1
- [ ] `a b c`
```

## Exit codes: did it work?

Every command ends with an **exit code**, a number: `0` means "it worked", anything else means
"something went wrong". `$?` holds the exit code of the last command:

```run
ls /etc > /dev/null
```

```run
echo $?
```

```run
ls /no-such-folder
```

```run
echo $?
```

(`> /dev/null` throws output away.) In your own script you choose the code with `exit`, for example
`exit 2`. Other programs and scripts read it to know what happened.

```quiz
A command finished with exit code 0. What does that mean?
- [x] It worked
- [ ] It failed with error number 0
- [ ] It didn't run at all
```

## Checks with `if [ … ]`

`[ … ]` is a **test**. It is true or false, and `if` decides what to do with the answer. Mind the
spaces inside the brackets: they are required.

- `[ -d PATH ]`: true if PATH is a **d**irectory
- `[ "$#" -ne 2 ]`: true if the number of arguments is **n**ot **e**qual to 2 (`-eq` is equal)
- `!` turns a test around: `[ ! -d PATH ]` is true if PATH is **not** a directory

Try it on one line:

```run
if [ -d /etc ]; then echo "yes, a folder"; else echo "no"; fi
```

```run
if [ ! -d /nope ]; then echo "/nope is not a folder"; fi
```

```quiz
Which test is true when there are not exactly two arguments?
- [x] `[ "$#" -ne 2 ]`
- [ ] `[ "$#" -eq 2 ]`
- [ ] `[ -d 2 ]`
```

## Errors go to stderr

A program has two outputs: **stdout** for its normal result, and **stderr** for error messages. On
screen they look the same, but they can be separated: `>` only catches stdout. That's why error
messages belong on stderr; then they never end up in the result.

See it with a command that fails. `> /dev/null` throws away stdout, yet the error still shows,
because it comes on stderr:

```run
ls /no-such-folder > /dev/null
```

`2> /dev/null` throws away stderr instead, and the error is gone:

```run
ls /no-such-folder 2> /dev/null
```

In your own script, `>&2` at the end of `echo` sends its text to stderr:

```run
echo "Something went wrong" >&2
```

```quiz
Where should a script print "Usage: backup.sh SOURCE DEST"?
- [x] To stderr, with `>&2`
- [ ] To stdout, like the result
- [ ] Into a file in /tmp
```

## Dates and archives

`date` prints the time, and `+…` chooses the format: `%Y` year, `%m` month, `%d` day, `%H` hours,
`%M` minutes, `%S` seconds. Great for unique file names:

```run
date +%Y-%m-%d_%H%M
```

`$( … )` puts a command's output into another command, here into a file name:

```run
echo "report-$(date +%Y%m%d).txt"
```

`tar` packs many files into one **archive**. `-c` **c**reate, `-z` compress with g**z**ip, `-f` the
archive **f**ile name. `-C FOLDER .` means "go into FOLDER and pack everything in it":

```run
tar -czf ~/skel.tar.gz -C /etc/skel .
```

`-t` lists what's inside an archive:

```run
tar -tzf ~/skel.tar.gz
```

```quiz
What does `tar -czf out.tar.gz -C /srv/www .` put into the archive?
- [x] Everything inside `/srv/www`
- [ ] Only the folder name `/srv/www`
- [ ] Everything in the current folder
```

## Safety first: `set -euo pipefail`

Put this line right after the shebang in every script you write:

```bash
set -euo pipefail
```

- `-e`: stop at the first command that fails, instead of carrying on with broken data
- `-u`: using a variable that was never set is an error (catches typos like `$SOUCRE`)
- `-o pipefail`: in `a | b`, a failure in `a` counts too

And always put variables in **double quotes**, like `"$1"`. Then a folder name with a space in it
stays one argument instead of two.

## You're ready

| Piece | What it does |
|---|---|
| `#!/usr/bin/env bash` + `set -euo pipefail` | First lines of a careful script |
| `chmod +x FILE` | Makes a script runnable |
| `$1`, `$2`, `$#` | Arguments, and how many there are |
| `if [ "$#" -ne 2 ]; then …; fi` | Do something when the count is wrong |
| `[ ! -d "$1" ]` | True if `$1` is not a directory |
| `echo "message" >&2` | Prints an error message to stderr |
| `exit 1` | Ends the script with an exit code |
| `mkdir -p "$2"` | Makes a folder if it doesn't exist |
| `date +%Y%m%d-%H%M%S` | A timestamp like `20261207-142501` |
| `tar -czf ARCHIVE -C FOLDER .` | Packs FOLDER's contents into ARCHIVE |

Write the script in `nano`, and test it with wrong arguments too, checking `echo $?` each time.
Press **Go to practice**.
