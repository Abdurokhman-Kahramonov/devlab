Attack only your own lab machines. Trying the same against someone else's system without
permission is a crime in most countries.

An image contains more than your program: a small Linux with its libraries, made by other people. In
this lesson you find out what is known to be broken in it, and how a pipeline can say no because of
it. You practise with two plain Alpine images, an old and a new one. The pipeline and the image of
`acme/hello` are for later.

Press **Run it** to try each command in the terminal.

## Holes with a number

When somebody finds a security hole in a program, it gets a public number, a **CVE**: for example
`CVE-2022-48174`. With it come a **severity** (LOW, MEDIUM, HIGH, CRITICAL) and the version in which
it is fixed. Everybody can read that list, attackers too. So an old program is not just old: its
weak points come with a manual.

A **scanner** compares the packages in an image with that list. Here it is **Trivy**:

```run
trivy --version
```

The list is a file that Trivy normally downloads fresh every few hours. In this course everybody uses the
same one, frozen on one day, so that you see what the lesson describes. In real life you want the
newest.

```quiz
An image was scanned in March: no findings. It hasn't changed since. A scan in June finds three
holes. How?
- [x] The holes were found and published in between
- [ ] Somebody changed the image secretly
- [ ] The scan in March was broken
> The image is the same, the knowledge about it has grown. So people scan again and again, also what
> is already running.
```

## The first scan

This Alpine is from May 2023:

```run
trivy image alpine:3.18.0
```

A long table. The important columns:

| Column | Meaning |
|---|---|
| Library | The package with the hole |
| Severity | How bad it is |
| Installed Version | What is in the image |
| Fixed Version | The first version without the hole. Empty: nobody has fixed it yet |

Too much to read? Show only what is really bad:

```run
trivy image --severity HIGH,CRITICAL alpine:3.18.0
```

And the same for a newer Alpine:

```run
trivy image --severity HIGH,CRITICAL alpine:3.25
```

Nothing. No program was repaired by hand here: somebody only wrote a newer version after `FROM`.
That is how most of these holes are closed.

```quiz
Trivy finds a CRITICAL hole in the package `libcrypto3` of your image. What do you do first?
- [ ] Repair the source code of OpenSSL
- [x] Build again on a newer version of the base image
- [ ] Ask the users to be careful
```

## Findings nobody can fix

A pipeline that is always red is soon ignored. If a hole has no fixed version yet, your team can't
do anything about it today. `--ignore-unfixed` leaves those out, so red always means "there is
something to do":

```run
trivy image --severity HIGH,CRITICAL --ignore-unfixed alpine:3.18.0
```

All of Alpine's findings have a fix, so nothing disappears here. On images based on Debian or Ubuntu the
difference is often big.

## Say no

A pipeline reads no tables. It looks at one number, the **exit code** of a command: 0 means fine,
everything else stops the job. Which one does Trivy give?

```run
trivy image -q --severity HIGH,CRITICAL alpine:3.18.0 >/dev/null; echo "exit code $?"
```

Zero, with a CRITICAL hole! Trivy only reports, unless you ask for more:

```run
trivy image -q --exit-code 1 --severity HIGH,CRITICAL alpine:3.18.0 >/dev/null; echo "exit code $?"
```

```run
trivy image -q --exit-code 1 --severity HIGH,CRITICAL alpine:3.25 >/dev/null; echo "exit code $?"
```

Now it is a gate: red for the old image, green for the new one.

```quiz
A pipeline runs `trivy image --severity CRITICAL my-app` as a step. The image has five CRITICAL
holes. What happens?
- [x] The holes are in the log, and the job goes on
- [ ] The job stops
- [ ] Trivy removes the holes
```

## Where the gate stands

In a workflow the steps run one after the other, and the first that fails stops the job. So the
order decides what the gate is worth:

| Order | A bad image … |
|---|---|
| build, push, scan | is in the registry already when the run turns red. Anybody may have pulled it |
| build, **scan**, push | never leaves the machine that built it |

It is like the check at the airport: before the plane, not after landing.

```quiz
Why is a scan after `docker push` too late?
- [ ] Trivy can't read images that were pushed
- [x] The red run doesn't take the image out of the registry again
- [ ] The registry deletes the scan
```

## Exceptions

Sometimes a finding doesn't matter for your app, and you want to go on. Trivy reads a file
`.trivyignore` with one number per line. Try it in a folder of its own:

```run
mkdir -p ~/practice && cd ~/practice && echo CVE-2022-48174 > .trivyignore && trivy image -q --severity CRITICAL alpine:3.18.0
```

Without the file there were three CRITICAL findings: one hole, in three packages. Now there are
none. The hole is still in the image; you only don't see it any more. Such a list needs a reason for
every line, and somebody who looks at it again. It is not a way to turn red into green: the next old
image has other holes, and in this lab the check brings one.

## Less inside, less to fix

The best way to have no holes in a package is not to have the package. An image can start
`FROM scratch`, which means empty: only your program, no shell, no package manager. For a program that
needs nothing else, there is hardly anything left to scan.

And the shell for the bad day? You can look into a running container without one inside it:
`docker logs`, or in Kubernetes `kubectl debug`, which brings its own tools along for a moment.

```quiz
Which image has the fewest packages that could have a hole?
- [ ] One based on `ubuntu`
- [ ] One based on `alpine`
- [x] One based on `scratch`
```

## Clean up

```run
cd ~ && rm -rf ~/practice
```

Now switch to **Practice**: there is an image with holes in the registry, and a pipeline that let it
through.
