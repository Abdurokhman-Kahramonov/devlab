GitLab puts everything into one product: code, merge requests, pipelines, a registry. Its pipeline file
looks different from GitHub's, but you know every idea in it. The practice is in `~/practice` and the
project `learner/practice`, so the real task stays untouched.

Press **Run it** to try each command in the terminal on the right.

## The same things, other names

| GitHub and Gitea Actions | GitLab CI |
|---|---|
| `.github/workflows/*.yml`, several files | `.gitlab-ci.yml`, one file |
| Pull request | Merge request |
| `on:` | `rules:` at each job, `workflow: rules:` for the whole pipeline |
| `needs:` gives the order | `stages:` give the order (`needs:` exists, too) |
| `steps:` with `run:` | `script:` |
| `actions/checkout` | Nothing to do: every job starts with the code |
| `github.sha` | `$CI_COMMIT_SHA` |
| Secret | CI/CD variable, *masked* and *protected* |
| `workflow_dispatch`, approval | `when: manual` |

## A first pipeline

```run
cd ~/practice && cat menu.txt .gitlab-ci.yml
```

Two **stages**. All jobs of one stage run at the same time; the next stage starts when they are all
green. The project `learner/practice` is still empty. Push it there:

```run
git init -q && git add . && git commit -qm "The menu" && git push -q http://gitlab/learner/practice main
```

Open the project in your browser, at
`http://<address of the VM gitlab>/learner/practice`, under **Build → Pipelines**; or ask for the newest
pipeline here:

```run
sleep 15; curl -s http://gitlab/learner/practice/-/pipelines.json | jq -c '.pipelines[0].details.stages[] | {name, label: .status.label}'
```

```quiz
Two jobs are in the same stage. When does the second one start?
- [x] At the same time as the first one, if a runner is free
- [ ] When the first one is green
- [ ] When somebody starts it
```

## Artifacts

Every job starts in a clean folder with nothing but the code. What a later job or a person needs has
to be kept as an **artifact**. The second job keeps `sorted.txt`, and everybody who may see the
project can fetch it:

```run
curl -sL "http://gitlab/learner/practice/-/jobs/artifacts/main/raw/sorted.txt?job=sorted"
```

Jobs of later stages get the artifacts of earlier ones by themselves. That is how you deploy **exactly
the file that was built and tested**, instead of building it again.

```quiz
Why does a build job keep its result as an artifact?
- [x] So that later jobs use exactly this file
- [ ] So that the tests run faster
- [ ] So that it is committed to Git
```

## A red test stops everything

```run
echo coffee >> menu.txt && git commit -qam "Something new" && git push -q http://gitlab/learner/practice main
```

```run
sleep 12; curl -s http://gitlab/learner/practice/-/pipelines.json | jq -c '.pipelines[0].details.stages[] | {name, label: .status.label}'
```

The stage `test` is `failed`, and `build` is `skipped`: it never ran. Take the coffee out
again, and add a third stage in the same commit:

```run
git revert --no-edit HEAD >/dev/null; sed -i 's/build\]/build, deploy]/' .gitlab-ci.yml
```

## Wait for a person

```run
printf '\nprint-menu:\n  stage: deploy\n  rules:\n    - if: $CI_COMMIT_BRANCH == "main"\n      when: manual\n  script:\n    - cat sorted.txt\n' >> .gitlab-ci.yml && tail -n 9 .gitlab-ci.yml
```

A job with **`rules:`** is in the pipeline only if one of them fits. This one says two things: only on
`main`, and only when somebody starts it.

```run
git commit -qam "Print the menu by hand" && git push -q http://gitlab/learner/practice main
```

```run
sleep 15; curl -s http://gitlab/learner/practice/-/pipelines.json | jq -c '.pipelines[0].details.stages[] | {name, label: .status.label}'
```

`manual action`: the pipeline stands still before the last stage. On the web page the job has a **play** button
(▶). Log in as `learner`, press it, and look at its output.

```quiz
Which lines make a job run only on main, and only when a person starts it?
- [x] `rules:` with `if: $CI_COMMIT_BRANCH == "main"` and `when: manual`
- [ ] `stage: deploy`
- [ ] `artifacts:` with `paths:`
```

## Merge requests

Without further words GitLab starts a pipeline for a **push** to any branch, and none for a merge
request. Most teams want the opposite: one for every merge request and one for `main`. The part
**`workflow:`** at the top of the file decides about whole pipelines:

```yaml
workflow:
  rules:
    - if: $CI_PIPELINE_SOURCE == "merge_request_event"
    - if: $CI_COMMIT_BRANCH == "main"
```

In a pipeline of a merge request, `$CI_COMMIT_BRANCH` is **empty**. So a job with the rule
`if: $CI_COMMIT_BRANCH == "main"` doesn't run there, while a job without `rules:` does.

## The same on gitlab.com

The file is the same there. Two things are different: the runners are GitLab's and start every job in
a container, so a job names an image (`image: golang:1.26`); and production usually isn't on the same
computer, so the job needs a login in a *masked* variable, as in lab 5.4.

## Clean up

```run
cd ~ && rm -rf ~/practice
```

Now switch to **Practice**. The project `learner/practice` can stay; a reset of the lab removes it.
