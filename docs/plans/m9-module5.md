# Plan: M9 — Module 5 "CI/CD" → v0.5

**Done (2026-12-16):** v0.5.0 released (steps 1–8 below); v0.5.1 brings the review's fixes. D43–D50 are still open for the owner's review.

Status: **started on the owner's word** (2026-12-15: "carry on with the next module, do whatever you
need to do, do not stop"). The owner was not there to approve D43–D50 one by one, so they are
decided here with their trade-offs and can still be changed; D43 is the one to look at first.

## Goal
Learners build the road from `git push` to a running app: a pipeline that tests every change, builds
an image once, keeps it in a registry, puts it on staging by itself and on production after a
person said yes. They write it for GitHub Actions' syntax first, then meet the two other systems they
will find at work, Jenkins and GitLab CI, and finally repair a broken pipeline. Seven labs, released
as **v0.5**.

**Done when:**
- every Module 5 lab (5.1–5.7) passes the real-VM cycle `start → check FAIL → solve → check PASS
  → reset → check FAIL` (`LabCycleVmTest`) in the `labs-e2e` Module 5 job, and locally (Windows/HCS)
  as far as this machine's connection allows; Modules 1–4 stay green;
- `devlab lint` and shellcheck are green;
- every lab has `TUTORIAL.md` (6.7), `README.md`, 3 hints and `solution/`; every `run` command of
  every tutorial has been run on a real VM as `learner`;
- v0.5.0 is published by `release.yml`, and 5.1 and 5.7 were done by hand with the packaged app on
  Windows. macOS/Linux as in D25.

## Design

### Where the pipelines run (D43)
§13's outline uses the learner's own GitHub account. Three facts speak against it as the base of the
module:
- GitHub itself recommends self-hosted runners for **private** repositories only: anyone can open a
  pull request from a fork and run code on the machine. 5.3 would teach exactly that on a public
  repository, or need a private one, where environments with approvals cost money.
- `labs-e2e` can't solve a lab that needs a person's GitHub account and token, so no lab would be
  tested the way all others are.
- A token for the learner's real account would have to be stored in a lab VM.

So the VM `ci` runs **Gitea** with **Gitea Actions**. Its documentation says it is designed to be
compatible with GitHub Actions: the same workflow files in the same syntax, pull requests, protected
branches, secrets, a container registry, its own runner. Each tutorial ends with "The same on
GitHub": what is different there. 5.1's last section shows how to push the finished repository to the
learner's own GitHub account, unchecked and optional.

Known differences (docs.gitea.com, 2026-12): `environment:` (deployment approvals) is ignored, so
5.4 promotes with a second, manually started workflow; the automatic token can't push images, so 5.2
uses an access token in a secret, which is the lesson anyway.

### The VMs (D44, D45)
```
ci (4 CPU / 4 GB / 25 GB)                          gitlab (4 CPU / 6 GB / 30 GB), 5.6 only
├── Gitea 28 + SQLite, :3000 (git, UI, registry)   ├── GitLab CE 19, :80, slimmed down (its own
├── gitea-runner 6, jobs on the host (D46)         │   guide for little memory)
├── Docker Engine (D27)                            └── gitlab-runner, shell executor
├── k3d, one node: namespaces staging, production
└── Jenkins LTS 2.580 (started only in 5.5)
```

| Part | Pin | Download (amd64) |
|---|---|---|
| Gitea | 28.4.0 binary, SHA-256 | 119 MB |
| gitea-runner | 6.2.0 binary, SHA-256 | 17 MB |
| Go | 1.26.12, SHA-256 (go-hello says `go 1.26`) | 67 MB |
| Node.js | current LTS, SHA-256 (JavaScript actions need it) | ~30 MB |
| `actions/checkout` | v7 as a repository inside Gitea, by commit | ~1 MB |
| k3d, k3s, kubectl, k3s system images | Module 4's pins | ~380 MB |
| Jenkins | 2.580.3 LTS `.war` and 57 plugins, each by SHA-256 | 54 MB + 49 MB |
| Docker | Docker's apt repository | 94 MB |
| GitLab CE + runner (VM `gitlab`) | 19.6.4 `.deb` and 19.6.2 binary, SHA-256 | 991 MB + 34 MB |

`ci` downloads ~1 GB once. All services are part of `clean`.

### The app
**go-hello** in every pipeline (D47), from a small repository `acme/hello`: it tests and builds in
seconds and needs no packages from the internet. The outline said shop; its Maven build downloads
150 MB from Maven Central, which already answers our CI runs with errors now and then (3.5).

### Labs (refined §13 table)

| ID | Level / min | Needs | Start state | Task | Check verifies |
|---|---|---|---|---|---|
| 5.1-first-pipeline | easy / 40 | 3.2 | Repository `acme/hello` without a pipeline; an open pull request with a bug that a test would find | Workflow: on pull requests and on `main`, `go vet`, `go test`, build; protect `main` so that only green changes can be merged; fix the pull request and merge it | Latest run on `main` is green; the check's own branch with a failing test gets a red status and can't be merged; a good one is green; the bug is fixed on `main` |
| 5.2-build-push-image | medium / 40 | 5.1, 3.7 | The pipeline of 5.1; a Dockerfile | Job `image` after the tests, only on `main`: build, tag with the commit, push to the registry; login with a token from a secret | The image of the newest commit is in the registry and answers with its version; none for a pull request; no token in the repository or the log; a red test → no image |
| 5.3-own-runner | medium / 35 | 5.1, 1.6 | No runner: jobs wait forever | Install the runner as a service with its own user and the label `ubuntu-latest`; start a job; read why a runner on a public repository is dangerous | Service enabled, not root, back after a kill; the runner is online with the label; the waiting job is done; the registration token isn't left in a readable file |
| 5.4-staging-production | hard / 45 | 5.2, 4.3 | Pipeline with the image job; namespaces `staging`, `production`; a kubeconfig limited to them as a secret | After the image job: deploy to staging and test it there; a second workflow, started by a person with a version, puts that image on production | Staging has the newest commit, production doesn't move by itself; after the check starts the promotion, production runs the **same digest**; an unknown version fails and changes nothing |
| 5.5-jenkins | medium / 45 | 5.2 | Jenkins with a pipeline job that points to `acme/hello`; no Jenkinsfile | `Jenkinsfile`: test, build, push (credentials from Jenkins), a question to a person before "release" | Last build is green with the stages; the check's commit with a failing test stops before the build; the password isn't in the log or the file; the `input` step waits |
| 5.6-gitlab-ci | medium / 45 | 5.2 | GitLab CE with the project and a runner | `.gitlab-ci.yml`: stages test → build → deploy, an artifact, a manual production job, rules for merge requests | Pipeline on `main` is green, production waits (`manual`); a merge request runs only the tests; a failing test stops the pipeline; the artifact is there |
| 5.7-push-to-production (B) | boss / 60 | 5.4 | The whole chain, with four faults | Repair it: `git push` is live on Kubernetes in under 5 minutes, and a failing test stays out | The check pushes a change: live on staging within 5 minutes; pushes a failing test: nothing changes; each fault's own line |

Order and IDs follow §13. 5.6 is the only lab that needs 6 GB; no other lab requires it, so a learner
with a small computer can leave it out.

### Checks for pipelines (D48)
- Ask the server's API (runs, statuses, packages, branch protection), never grade the text of a
  workflow file.
- **Prove it with the check's own commits**: on a branch `devlab-check-…` or, where `main` matters,
  a commit that is taken back afterwards. The check works in its own clone with its own account
  (`devlab`), never in the learner's folder. A `trap` closes its pull requests and deletes its
  branches, tags and images.
- Waits have limits and say what they waited for.

### CI (D50)
The Module 5 job appears in `labs-e2e` by itself. `ci` (4 GB) and `gitlab` (6 GB) don't run at the
same time, so both fit the hosted runner. Split above 60 minutes (D42).

## Files
- create: `labs/05-cicd/5.1-first-pipeline/` … `5.7-push-to-production/`
- create: `vms/ci.yaml`, `vms/ci-cloud-init.yaml`, `vms/gitlab.yaml`, `vms/gitlab-cloud-init.yaml`
- create: `vm-lib/gitea.sh`, `vm-lib/jenkins.sh`, `vm-lib/gitlab.sh`
- change: `vm-lib/k8s.sh` (number of agents as a setting)
- change: `labs/course.yaml`, `README.md`, `project.md` (§2, §4, §7, §13, §14, §17)

## Steps (one PR each, in order)
1. **project.md**: decisions and the Module 5 table. *Done when:* docs PR merged.
2. **`ci` VM + spike** (security review: downloads, ports, tokens). Measure and write down here:
   (a) memory with Gitea, the runner and the cluster, and with Jenkins on top; (b) everything is back
   after a restart and after restoring `clean`, also with a new VM address; (c) `actions/checkout`
   from the same instance, offline; (d) how long a run takes from push to green; (e) what
   `workflow_dispatch` and `concurrency` do in Gitea 28; (f) first-boot time and download.
   *Stop and re-open the decision* if workflows need the internet (D43) or 4 GB isn't enough (D44).
   *Status (2026-12-16):* done on Windows (HCS); see "Spike results (step 2)". No stop condition hit.
3. **Labs 5.1, 5.2** + `course.yaml`.
   *Status (2026-12-16):* done. Each lab was solved twice with a setup on the solved VM in between, its
   tutorial ran command by command as `learner`, and wrong solutions failed the lines they should
   (5.1: no protection, wrong check name, merged without a test; 5.2: no `needs`, images for pull
   requests, no version, a password or token in the repository). `vm-lib/hello-repo.sh` holds what
   all labs with `acme/hello` share.
4. **Labs 5.3, 5.4.**
   *Status (2026-12-16):* done, tested as step 3. Wrong solutions tried for 5.3: not enabled at boot, no
   restart, root, the group `docker`, a wrong label; for 5.4: a promotion that doesn't look
   whether the version exists, no second workflow, staging's job also changing production. Found on
   the way: right after a rollout the Ingress can still reach an old pod for a moment, so a pipeline's own test has to ask more than once
   (5.4's tutorial says so).
5. **Lab 5.5** + Jenkins.
   *Status (2026-12-16):* done, tested as step 3. Jenkins runs from its `.war` file as a service (not in
   a container: its jobs use Go and Docker on the VM, as the runner's do), with 57 plugins, each pinned
   by SHA-256. It is installed with the VM and only started by 5.5, whose setup makes it from scratch:
   8 s. Memory with Jenkins: 1.9 GB of 3.9 GB in use. Wrong solutions tried: no question, tests
   ignored, a second build after the question.
6. **`gitlab` VM + lab 5.6.** *Re-open D45* if GitLab doesn't run well in 6 GB.
   *Status (2026-12-16):* done, tested as step 3. GitLab 19.6.4 from its `.deb` (1 GB) with the
   settings for little memory uses 2.9 to 3.4 GB of 5.9 GB; the first boot takes about 11 minutes on
   a good connection; after a restart of the VM it answers within 40 s; a pipeline with three stages
   takes 10 s. The deployment goes to a systemd service on the same VM, so no cluster is needed. A
   reset removes the projects through the API; GitLab keeps deleted top-level groups for days, so
   the group `acme` stays and gets its settings back. Wrong solutions tried: deploys without a
   person, tests ignored, no rules for merge requests, a build in merge requests, a second build in
   the last stage.
7. **Lab 5.7** (boss).
   *Status (2026-12-16):* done, tested as step 3. The four faults: the workflow listens to `master`; a
   failing test is ignored (and hides a real bug); the registry token was deleted; the last job deploys
   an image name that nobody pushes. Leaving any one of them in keeps the lab unsolved. A change of
   the check is live about 14 s after its push.
   *Done when (3–7, each):* as in M8: cycle green, lint + shellcheck, tutorials run as `learner`,
   Check twice, setup on a solved VM, wrong solutions fail only their own lines.
8. **Release v0.5.**
   *Status (2026-12-16):* Windows by hand (packaged 0.5.0 app image, own data folder, Windows 11, HCS,
   Multipass 1.17, new VMs): doctor all OK. **5.1** start 898 s (creates `ci`; 337 s in step 2, the
   connection here varies) → 2/10 → solved → 10/10 → reset 54 s → 2/10; **5.7** start 70 s → 0/6 →
   solved → 6/6, the check's change live after 12 s → reset → 0/6; **5.6** start 637 s (creates
   `gitlab`) → 0/8 → solved → 8/8 → reset → 0/8. The full cycle of all seven labs on Windows: six
   green, 5.6 failed at its reset because GitLab's service manager wasn't up yet; fixed, recreated on
   purpose, and green afterwards. Security review of everything since 0.4.0: the app's own code is
   unchanged, so the checks of the login code, Host and 127.0.0.1 weren't repeated; in the lab helpers
   two things were fixed (tokens on a command line in Jenkins' setup; `deploy-hello` read its file
   as root). Every new download is checked by SHA-256, digest or commit id.
   *Released (2026-12-16):* tag `v0.5.0` → `release.yml` built, smoke-tested and published all eight
   packages and `SHA256SUMS`; the downloaded files all match it, and the Windows zip starts, says
   0.5.0 and lists 45 labs.

## Decisions

| # | Topic | Options and trade-offs | Chosen |
|---|---|---|---|
| D43 | GitHub or a local server | (a) **Gitea + Gitea Actions in the VM**: GitHub's workflow syntax, no account, offline, every lab tested in CI; looks a little different from github.com; (b) the learner's GitHub account, as §13 outlined: the real thing, but see the three problems above; (c) Forgejo: its docs say it is *not* designed to be compatible. | **(a)**, with "The same on GitHub" in every tutorial |
| D44 | VM `ci` | (a) **one VM, 4 CPU / 4 GB / 25 GB**, with a one-node cluster as the place to deploy to; (b) `ci` + Module 4's `k8s`: closer to real life, 8 GB of memory; (c) deploy to plain Docker: lighter, but §13's boss ends on Kubernetes. | **(a)** |
| D45 | GitLab | (a) **its own VM, 6 GB (`big`), only for 5.6**; GitLab's guide for small installs says 2.5 GB + swap, its requirements page 8 GB; (b) leave GitLab out. | **(a)**; nothing depends on 5.6 |
| D46 | Where jobs run | (a) **directly on the VM** (`ubuntu-latest:host`), as the user `gitea-runner`: fast, no 500 MB job image; jobs aren't isolated, which 5.3 explains; (b) in Docker, as Gitea's default. | **(a)**: the VM is throwaway |
| D47 | App in the pipelines | (a) **go-hello**: seconds, offline; (b) shop: closer to the Java modules, minutes per run and Maven Central every time. | **(a)** |
| D48 | How checks prove it | (a) **server API + the check's own commits**; (b) reading the workflow file. | **(a)** |
| D49 | Tools' versions | All pinned by SHA-256 or digest, as D28/D35. | as before |
| D50 | CI and limits | Existing matrix (D42). First-boot limits stay at 30 minutes; if `gitlab` needs more on a slow connection, the limit becomes a setting of the VM. | as before |

## Spike results (step 2)
Measured on 2026-12-16 in the VM `ci` (4 CPU / 4 GB, Windows 11, HCS):

| Question | Result |
|---|---|
| (a) Memory | Gitea, the runner, Docker and the idle cluster use 1.3 to 1.4 GB of 3.9 GB; 2.5 GB are free for jobs and for Jenkins (measured again in step 5). Disk: 5.4 GB used. |
| (b) Restart | Gitea answers at once, the runner is online and the cluster ready 20 s after the VM's boot. Everything inside uses the name `ci`, so a new address changes nothing; `PUBLIC_URL_DETECTION = auto` makes the web page show links with whatever address the browser used. |
| (c) `actions/checkout` from this server | Works: `DEFAULT_ACTIONS_URL = self` and a repository `actions/checkout` with the pinned commit's files. Its own workflows have to be switched off (`has_actions: false`), or they keep the only runner busy. Go is in the VM and the app has no dependencies, so a run downloads nothing. |
| (d) Speed | Push to tested, built and pushed image: 16 s the first time, 5 to 8 s later. |
| (e) Syntax | `workflow_dispatch` with inputs, `concurrency` and `needs`/`if` work; `environment:` is accepted and ignored. |
| (f) First boot | 337 s for the whole `multipass launch` on a good connection. |

More that the labs rely on:
- **Reset** restores Gitea, its registry and the runner from an archive made at first boot and deletes
  the namespaces; the cluster itself stays. A setup takes 4 s.
- A list of `insecure-registries` switches off Docker's exception for `localhost`, so
  `localhost:5000` (the cluster's registry) has to be in it next to `ci:3000`.
- **Asking without merging**: a merge request with a wrong `head_commit_id` gets 405 when the branch
  protection forbids the merge and 409 when only the commit is wrong. Checks use that.

Security review of the step: every download has a pinned SHA-256 or digest; the accounts' passwords
and tokens are random except the learner's, which is public on purpose (the VM is on
Multipass's private network; see the review of 2026-12-16 at the end); administrator tokens are readable by root only and never on a command
line; nothing listens on the learner's computer itself. Jobs run as `gitea-runner`, which may use
Docker and is therefore as good as root **inside the VM** (D46); 5.3 teaches exactly that.

## Risks / open questions
- **GitLab's size**: ~1.4 GB to download and minutes to start. If it is too slow or too big, 5.6 waits
  for a later version instead of holding up v0.5.
- **Gitea's address**: the VM gets a new address after a computer restart. Inside the VM everything
  uses the name `ci`; the browser uses the address.
- **The registry speaks plain HTTP** inside the VM: Docker and the cluster get an exception for
  exactly `ci:3000`; the tutorial says that this is for the lab only.
- **Differences between Gitea and GitHub** could confuse someone who later opens github.com: hence
  the closing section of every tutorial.
- Memory on 8 GB computers can't be tested here (as D34).

## Review of 2026-12-16
After the release of v0.5.0, the agents code-reviewer, security-reviewer and tester went through
Modules 4 and 5. The security review found nothing critical or high. What they found here and is
fixed now:
- **Interrupted checks.** A check that was killed could take the learner's newer commits back, leave
  workflows switched off, or leave its own commits on a protected `main`. Now the state to bring back
  stays on disk (`$DEVLAB_CHECK_STATE`) until everything is back, only the check's own commits are
  removed, and the next check finishes what a killed one left. What the learner pushed or deployed
  in between stays. Only one check runs at a time, and a check doesn't push when it couldn't take its
  commits back (a protected `main`); it says so instead.
- **Node.js didn't start** in the `ci` VM (`libatomic1` was missing). The runner hid this by
  downloading another Node.js for every fresh lab, so labs failed without internet. Now the library is
  installed, also in existing VMs at the next start or reset of a lab, and the runner uses our pinned Node.js.
- **Jenkins**: a build is ended before it is deleted; otherwise it kept its executor for good.
- **Correct solutions that failed**: 5.1 with `on: [push, pull_request]`, 5.5 with waiting builds.
- **Wrong solution that passed**: 5.4 with a `promote.yml` that changes production and takes it back.
- **5.2**: the check brings moving tags such as `latest` back to the learner's image.

Known and left as it is: 5.1 doesn't notice a missing `go vet` or `go build`, and 5.4 doesn't notice a
staging job without `rollout status` (D48: the result is graded, not the text of the workflow).

Tested by killing the checks of 5.4, 5.5 and 5.6 at several moments and checking again, and by
letting GitLab's token expire (the next reset renews it). Known: the `git revert` that a check
suggests can end in a conflict if the learner changed the same line of the README as the check.

Gitea, Jenkins and GitLab have a public password and answered to every host name, so a website could
have reached them through DNS rebinding while the VM runs. It concerned the VM, not the computer
itself. Since 0.5.1 they refuse foreign host names (D51). A VM created by 0.5.0 gets that at every
Reset and every Start of another lab, because its snapshot `clean` stays the old one; `ci` needs
internet for it each time, and says so otherwise. Deleting the VM repairs it for good. A website that
guesses the address can still read public GitLab projects, so nothing private belongs there.

Sources: [Gitea Actions compared to GitHub Actions](https://docs.gitea.com/usage/actions/comparison),
[Gitea runner](https://docs.gitea.com/runner/registration/),
[GitHub on self-hosted runners](https://docs.github.com/en/actions/how-tos/manage-runners/self-hosted-runners/add-runners),
[Forgejo Actions and GitHub](https://forgejo.org/docs/latest/user/actions/github-actions/),
[GitLab with little memory](https://docs.gitlab.com/omnibus/settings/memory_constrained_envs/),
[GitLab requirements](https://docs.gitlab.com/install/requirements/).
