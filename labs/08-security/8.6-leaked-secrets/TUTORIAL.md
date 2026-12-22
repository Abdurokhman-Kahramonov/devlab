Attack only your own lab machines. Trying the same against someone else's system without
permission is a crime in most countries.

A password in a Git repository is one of the most common ways into a company. In this lesson you see
why deleting it doesn't help, let **gitleaks** find it, and build the scan that stops it before it
gets in. You practise in a repository of your own, so the real task stays untouched.

Press **Run it** to try each command in the terminal.

## Git forgets nothing

A small repository, with a token in it. It is made up, right here from random letters:

```run
mkdir -p ~/practice && cd ~/practice && git init -q && echo "token = \"ghp_$(tr -dc 'A-Za-z0-9' </dev/urandom | head -c 36)\"" > settings.ini && git add . && git commit -qm "Settings"
```

Somebody notices and removes the file:

```run
git rm -q settings.ini && git commit -qm "Oops, remove the token" && ls
```

Gone? Ask the history:

```run
git log -p --format='%h %s' -- settings.ini | cat
```

Both commits are there, with the token in full. Everybody who can clone the repository can read
that, today and in ten years.

```quiz
A password was committed on Monday and removed on Tuesday. Who can still read it?
- [x] Everybody who can read the repository
- [ ] Only the person who committed it
- [ ] Nobody
> A commit is never changed by a later one. The new commit only says "this line is gone now".
```

## Let a program look

Nobody reads thousands of commits. **gitleaks** does, with a few hundred rules for how secrets look:
the start `ghp_` of a GitHub token, the `AKIA` of an Amazon key, or a word like `password` followed by
something that looks random.

```run
gitleaks git -v .
```

| Line | Meaning |
|---|---|
| Finding, Secret | What it found, and in which text |
| RuleID | Which rule found it |
| File, Line, Commit | Where |
| Fingerprint | Commit, file, rule and line in one word: the name of exactly this finding |

It found the token although the file is gone, because it reads the **commits**. `gitleaks dir` reads
only the files that are there now:

```run
gitleaks dir -v .
```

`no leaks found`: true for the files, wrong for the repository.

For a script, the same as JSON. `jq` picks what you need:

```run
gitleaks git --report-format json --report-path /tmp/practice.json . ; jq -r '.[] | [.Commit, .File, .RuleID] | join(" ")' /tmp/practice.json
```

## Rotate, don't hide

What do you do with a leaked secret? The order matters:

1. **Make it worthless**: change the password, delete the token. Now, not after lunch.
2. Give the new one to every program that needs it.
3. Look in the logs whether somebody used the old one.
4. Only then think about cleaning up.

Rewriting the history to remove a secret is possible, but it breaks every copy your colleagues have,
and it doesn't reach the copies you don't know about. Once the secret opens nothing, it can stay in
the history.

Try it with a real token. This makes one for you, which may read who you are:

```run
curl -s -u learner:learner-devlab -H 'Content-Type: application/json' -d '{"name":"practice","scopes":["read:user"]}' http://ci:3000/api/v1/users/learner/tokens | jq -r .sha1 > /tmp/token
```

```run
curl -s -H "Authorization: token $(cat /tmp/token)" http://ci:3000/api/v1/user | jq .login
```

It opens your account. Delete it on the server and try again:

```run
curl -s -X DELETE -u learner:learner-devlab http://ci:3000/api/v1/users/learner/tokens/practice; curl -s -o /dev/null -w '%{http_code}\n' -H "Authorization: token $(cat /tmp/token)" http://ci:3000/api/v1/user
```

`401`: the server doesn't know it any more. Whoever has a copy has 40 useless characters.

On the web page the same is under your picture → **Settings** → **Applications**; the password is
under **Account**.

```quiz
Your token is in a public repository. What is the first step?
- [ ] Remove it from the file and push
- [x] Delete the token on the server
- [ ] Make the repository private
- [ ] Rewrite the history
> Programs search public repositories all day and try what they find within minutes.
```

## Not every finding is a secret

Tests need examples: a key that looks right and opens nothing. gitleaks can't know that. You can
tell it, in the file `.gitleaksignore`, one **fingerprint** per line:

```run
jq -r '.[].Fingerprint' /tmp/practice.json > .gitleaksignore && gitleaks git .
```

`no leaks found`, and the next real secret is still found, because a fingerprint names one line of one
file in one commit. Ignoring a whole file or a whole rule is quicker to write, and one day a real key
sits in exactly that place.

```quiz
`.gitleaksignore` has the fingerprint of a fake key in `app_test.go`. Tomorrow somebody commits a
real key into the same file. What does gitleaks do?
- [x] It reports the real key
- [ ] It ignores it, the file is on the list
- [ ] It asks which one is real
```

## Stop it at the door

The best moment to find a secret is before it gets to `main`. So a pipeline scans every pull request.
A pipeline looks at the **exit code** of a command: 0 is fine, everything else is red. gitleaks
gives 1 when it finds something:

```run
rm .gitleaksignore; gitleaks git --no-banner . ; echo "exit code $?"
```

A pull request should answer for its **own** commits, not for mistakes from years ago.
`--log-opts` says which commits to read, in the words of `git log`. A branch with one harmless commit:

```run
git switch -q -c feature && echo "hello" > notes.txt && git add . && git commit -qm "Notes"
```

```run
gitleaks git --no-banner --log-opts="main..HEAD" .
```

Read `main..HEAD` as: everything in HEAD that `main` doesn't have. One commit scanned, no leaks.

Two traps wait in the pipeline:

- `actions/checkout` fetches only the newest commit. A secret that came in the first commit of the pull
  request and left in the second is then invisible. `fetch-depth: 0` fetches them all:

```
- uses: actions/checkout@v7
  with:
    fetch-depth: 0
```

- There, `main` is called `origin/main`.

And the log of a run is readable too: `--redact` prints the finding without the secret.

```quiz
The first commit of a pull request adds a password, the second removes it. The pipeline scans only the
newest files. What happens after the merge?
- [x] The password is in the history of `main`, and nobody was warned
- [ ] Git merges only the second commit
- [ ] The password is nowhere any more
```

A red run alone stops nobody. Like in lab 5.1, the **protection** of `main` has to ask for the check:
**Settings → Branches**, with its name, *workflow / job (event)*.

A gate on the server is the last line. Many teams run gitleaks also on their own computer before every
commit, because a secret that never leaves it doesn't have to be rotated.

## Clean up

```run
cd ~ && rm -rf ~/practice /tmp/practice.json /tmp/token
```

Now switch to **Practice**: two people say they removed it right away.
