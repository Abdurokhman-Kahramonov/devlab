In the last lab the pipeline said yes or no. Now it also **produces** something: an image that can be
started anywhere. In this lesson you push an image to a registry from a pipeline, with a token that
nobody can read. The practice is in `~/practice` and the repository `learner/practice`, so the real
task stays untouched.

Press **Run it** to try each command in the terminal on the right.

## Build once

A common mistake is to build the program again for every place it runs: once for the tests, once for
staging, once for production. Three builds can be three different programs. Instead:

1. test the code,
2. build **one** image of it,
3. keep the image in a **registry** and use exactly that one everywhere.

So each image needs a name that never means anything else. The best one is there already: the
**commit**, 40 characters that Git calculates from the content.

```quiz
Why is the commit a better image tag than `latest`?
- [x] It always means the same code; `latest` means something else after every build
- [ ] It is shorter
- [ ] Registries don't allow `latest`
```

## The registry

The Git server of this VM has a registry too, at `ci:3000` (you ran your own in lab 3.7; GitHub's is
called `ghcr.io`). Image names there start with the owner: `ci:3000/learner/…`. Anybody may pull a
public image; to push one you log in.

Not with your password: a pipeline gets an **access token**, which can do less than you and can be
deleted at any time. On the web page you create one under your picture → **Settings** →
**Applications**. This does the same, for a token that may only write packages:

```run
curl -s -u learner:learner-devlab -H 'Content-Type: application/json' -d '{"name":"practice","scopes":["write:package"]}' http://ci:3000/api/v1/users/learner/tokens | jq -r .sha1 > ~/practice/token
```

```run
wc -c ~/practice/token
```

Forty characters and a line end. The server shows a token **once**; it only keeps a fingerprint of
it. Who has the token can push images in your name.

```quiz
A token was pushed to a Git repository by mistake. What now?
- [x] Delete the token on the server and create a new one
- [ ] Remove it from the file in a new commit
- [ ] Make the repository private
> The old commit still has it, and somebody may have copied it already.
```

## A secret

The pipeline needs the token, the repository must not contain it. That is what **secrets** are for:
values the server keeps encrypted and hands only to running jobs. First the repository:

```run
cd ~/practice && cat ci.yml
```

```run
mkdir -p .github/workflows && mv ci.yml .github/workflows/ && echo token > .gitignore
```

```run
git init -q && git add . && git commit -qm "An image from a pipeline"
```

A branch that isn't `main` first, to see the difference in a minute:

```run
git switch -q -c try && git push -q http://ci:3000/learner/practice try
```

Now the secret. On the web page: repository → **Settings** → **Actions** → **Secrets**. Here
(`-d @-` reads from the pipe, so the token doesn't show up in the list of processes):

```run
jq -R '{data: .}' token | curl -s -X PUT -u learner:learner-devlab -H 'Content-Type: application/json' -d @- http://ci:3000/api/v1/repos/learner/practice/actions/secrets/REGISTRY_TOKEN
```

```run
rm token
```

In the workflow, the secret goes to one step as an environment variable and to Docker through
standard input:

```
- run: echo "$TOKEN" | docker login ci:3000 -u learner --password-stdin
  env:
    TOKEN: ${{ secrets.REGISTRY_TOKEN }}
```

`--password-stdin` keeps it off the command line, where every user of the machine could read it. In
the logs, the server replaces secrets by `***`.

## Jobs that wait for each other

Look at the workflow again: it has two jobs.

| Line | Meaning |
|---|---|
| `needs: test` | Wait for `test`; if it failed, skip this job |
| `if: github.ref == 'refs/heads/main'` | Only on the branch `main` |

Without `needs`, jobs run side by side, and the image of a broken commit would be in the registry.
On the branch `try`, the job `image` was skipped:

```run
sleep 10; curl -s http://ci:3000/api/v1/repos/learner/practice/commits/try/status | jq '.statuses[] | {context, status}'
```

Now push the same commit as `main`:

```run
git push -q http://ci:3000/learner/practice try:main
```

```run
sleep 20; curl -s http://ci:3000/api/v1/repos/learner/practice/commits/main/status | jq '.statuses[] | {context, status}'
```

```quiz
The job `image` has no `needs: test`. The tests fail. What happens?
- [x] The image is built and pushed anyway
- [ ] The image isn't built
- [ ] The whole run is stopped
```

## What is in the registry?

```run
curl -s -u learner:learner-devlab 'http://ci:3000/api/v1/packages/learner?type=container' | jq -r '.[].version'
```

The long one without `sha256:` is your commit. Compare it with:

```run
git rev-parse HEAD
```

Anybody can start exactly this version now, and the other way round: from a running image you find
the code it was made from. Ask the image:

```run
docker pull -q ci:3000/learner/practice:$(git rev-parse HEAD)
```

```run
docker image inspect -f '{{json .Config.Labels}}' ci:3000/learner/practice:$(git rev-parse HEAD)
```

## The same on GitHub

- The registry is `ghcr.io`, the image `ghcr.io/OWNER/hello`.
- You don't need a token of your own: every run gets `secrets.GITHUB_TOKEN`, and
  `permissions: packages: write` in the job lets it push. Gitea's automatic token can't do that, so
  here you made one.
- Every job there runs on a **new** VM. Here the runner keeps its Docker login between jobs, which is
  one reason to give it a token that can do so little.

## Clean up

```run
docker image rm ci:3000/learner/practice:$(git rev-parse HEAD)
```

```run
curl -s -X DELETE -u learner:learner-devlab http://ci:3000/api/v1/repos/learner/practice
```

```run
curl -s -X DELETE -u learner:learner-devlab http://ci:3000/api/v1/users/learner/tokens/practice
```

```run
cd ~ && rm -rf ~/practice
```

Now switch to **Practice** and give every version of `hello` its image.
