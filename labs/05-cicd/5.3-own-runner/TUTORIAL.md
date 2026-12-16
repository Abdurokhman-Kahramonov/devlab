A Git server doesn't run your tests. It keeps a list of jobs, and **runners** ask for them: programs
on some machine that fetch a job, do it, and send back the output. GitHub lends you runners; many
companies use their own, because jobs need more power, a special machine, or a network that nobody
outside may reach. In this lesson you start a runner by hand and see what a job can see. The practice
is in `~/practice` and the repository `learner/practice`, so the real task stays untouched.

Press **Run it** to try each command in the terminal on the right.

## A job nobody does

This workflow asks for a runner with the label `practice`:

```run
cd ~/practice && cat who.yml
```

```run
mkdir -p .github/workflows && mv who.yml .github/workflows/ && echo runner > .gitignore
```

```run
git init -q && git add . && git commit -qm "Who are you?" && git push -q http://ci:3000/learner/practice main
```

```run
sleep 3; curl -s http://ci:3000/api/v1/repos/learner/practice/commits/main/status | jq '.statuses[] | {context, status, description}'
```

It is `pending`, and stays that way. Nothing is broken; there is just nobody who does the work.

```quiz
A run says "Waiting" for an hour. What do you check first?
- [x] Whether a runner with the label from `runs-on` is online
- [ ] Whether the tests are too slow
- [ ] Whether the workflow file has a mistake
```

## Register

A runner introduces itself once, with a **registration token**. On the web page it is in the
repository under **Settings → Actions → Runners → Create new Runner**. A runner registered there
only gets jobs of this repository. Here is the same from the command line:

```run
mkdir runner && curl -s -X POST -u learner:learner-devlab http://ci:3000/api/v1/repos/learner/practice/actions/runners/registration-token | jq -r .token > runner/token
```

```run
cd ~/practice/runner && gitea-runner register --no-interactive --instance http://ci:3000 --name practice --labels practice:host --token "$(cat token)"
```

| Option | Meaning |
|---|---|
| `--instance` | Address of the server. The runner calls the server, never the other way round, so it works behind a firewall |
| `--labels practice:host` | Takes jobs with `runs-on: practice` and runs them directly on this machine |
| `--token` | Only for registering |

The runner traded the token for a login of its own, in the file `.runner`:

```run
ls -l .runner && jq '{name, address, labels}' .runner
```

Only its owner can read the file, and that is right: who has it can pose as this runner and gets the
jobs, with their secrets.

```quiz
In which direction does the connection between server and runner go?
- [x] The runner connects to the server and asks for work
- [ ] The server connects to the runner over SSH
- [ ] Both need an open port
```

## Start it

```run
(gitea-runner daemon > daemon.log 2>&1 &)
```

```run
sleep 8; tail -n 4 daemon.log
```

The waiting job was done at once:

```run
curl -s http://ci:3000/api/v1/repos/learner/practice/commits/main/status | jq '.statuses[] | {context, status, description}'
```

## What a job can see

Now look at the output of this job:

```run
curl -s -u learner:learner-devlab http://ci:3000/api/v1/repos/learner/practice/actions/jobs/$(curl -s -u learner:learner-devlab http://ci:3000/api/v1/repos/learner/practice/actions/runs | jq '.workflow_runs[0].id' | xargs -I{} curl -s -u learner:learner-devlab http://ci:3000/api/v1/repos/learner/practice/actions/runs/{}/jobs | jq '.jobs[0].id')/logs | cut -c30- | grep -v '::'
```

`whoami` says `learner`, and the job listed your home folder. **A job can do everything that the
runner's user can do.** Whoever can change the workflow can run commands on this machine. That is
why a runner

- has a user of its own, which owns nothing else;
- isn't in the group `sudo`, and not in `docker` either: who may start containers can mount the whole
  disk into one, and is root in all but name;
- never belongs to a **public** repository: there anybody in the world can open a pull request, and
  with it, run commands on your machine. GitHub says the same in its documentation.

```quiz
Why is the group `docker` dangerous for a runner's user?
- [x] With Docker it can become root on the machine
- [ ] Containers are slow
- [ ] Docker needs a password
```

```quiz
A public repository uses a runner in your company's network. What is the danger?
- [x] A stranger's pull request can run commands inside your network
- [ ] The runner could become slow
- [ ] None, pull requests have to be merged first
> Pipelines for pull requests run **before** the merge. That is their job.
```

## As a service

This runner ends with the machine's next restart. A real one is a **systemd service** (lab 1.6):
it starts at boot, as its own user, and comes back after a crash. The important lines:

```
[Service]
User=runner
WorkingDirectory=/var/lib/runner
ExecStart=/usr/local/bin/gitea-runner daemon
Restart=always
```

`WorkingDirectory` is the folder with the file `.runner`.

## The same on GitHub

The program there is `actions/runner`: `config.sh` registers, `svc.sh install` writes the service. The
idea is the same, down to the registration token. The label `self-hosted` is always there, and
workflows say `runs-on: self-hosted`. The safest kind is an **ephemeral** runner: a fresh machine
for one job, thrown away afterwards.

## Clean up

```run
pkill -u learner -x gitea-runner
```

```run
curl -s -X DELETE -u learner:learner-devlab http://ci:3000/api/v1/repos/learner/practice
```

```run
cd ~ && rm -rf ~/practice
```

Now switch to **Practice**: a run of `acme/hello` has been waiting long enough.
