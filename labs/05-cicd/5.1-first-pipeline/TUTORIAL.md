Tests only help when somebody runs them. **Continuous integration** (CI) means that the server runs
them, for every change, before it gets into the main branch. In this lesson you give a small
practice repository a pipeline, watch it fail, and repair it. The practice is in `~/practice` and
the repository `learner/practice`, so the real task stays untouched.

Press **Run it** to try each command in the terminal on the right.

## The server

This VM runs **Gitea**, a Git server like GitHub, with web page, pull requests and pipelines. Its
pipelines are called Actions and read the same files as **GitHub Actions**. Open the web page in your
browser: `http://ADDRESS:3000`, user `learner`, password `learner-devlab`. The address is the first
one here:

```run
hostname -I
```

Inside the VM the same server is called `ci`:

```run
curl -s http://ci:3000/api/v1/version
```

## A program and its test

A program can be anything with a command that says "fine" or "broken". In `~/practice` are a script
that greets and a test for it:

```run
cd ~/practice && cat greet.sh test.sh
```

```run
./test.sh; echo "exit code $?"
```

**The exit code decides.** A pipeline knows nothing about your language: `0` is green, anything else
is red. `go test`, `mvn test` and `pytest` all end with an error code when a test fails.

```quiz
How does a pipeline know that a test failed?
- [x] The command ended with an exit code other than 0
- [ ] It searches the output for the word "error"
- [ ] The test tool sends it a message
```

## The workflow file

A pipeline is a YAML file in the folder **`.github/workflows/`** of the repository. One for this
script is ready; put it there:

```run
mkdir -p .github/workflows && mv ci.yml .github/workflows/
```

```run
cat .github/workflows/ci.yml
```

| Part | Meaning |
|---|---|
| `on` | When it runs: here for pull requests, and for pushes to `main` |
| `jobs` | What runs. Each job gets a fresh folder; several jobs run side by side |
| `runs-on` | The label of the **runner**, the machine that does the work |
| `steps` | One after the other. The first that fails stops the job |
| `uses` | A ready-made step, an **action**. `actions/checkout` gets your code |
| `run` | A command |

Forgetting `actions/checkout` is the classic mistake: the folder of a job starts **empty**.

```quiz
A job has one step, `run: ./test.sh`, and fails with "No such file". What is missing?
- [x] The step `uses: actions/checkout@v7`
- [ ] A second runner
- [ ] `on: push`
```

## The first run

Make the folder a Git repository, commit and push. This server creates the repository on its side at
the first push:

```run
git init -q && git add . && git commit -qm "A greeting with a test"
```

```run
git push -q http://ci:3000/learner/practice main
```

```run
git remote add origin http://ci:3000/learner/practice
```

The run needs a few seconds. On the web page it is in the tab **Actions** of the repository. The
result is also attached to the **commit**, as a **status check**:

```run
sleep 12; curl -s http://ci:3000/api/v1/repos/learner/practice/commits/main/status | jq '.statuses[] | {context, status}'
```

Remember the name of the check: `ci / test (push)` is *workflow / job (event)*. You need it in a
minute.

## A change that breaks something

Nobody should push straight to `main`. The usual way is a **branch** and a **pull request**:

```run
git switch -q -c polite
```

```run
sed -i 's/Hello/Good morning,/' greet.sh && git commit -qam "More polite"
```

```run
git push -q origin polite
```

Open the pull request. You would press **New Pull Request** on the web page; this does the same:

```run
curl -s -u learner:learner-devlab -H 'Content-Type: application/json' -d '{"title":"More polite","head":"polite","base":"main"}' http://ci:3000/api/v1/repos/learner/practice/pulls | jq .number
```

```run
sleep 12; curl -s http://ci:3000/api/v1/repos/learner/practice/commits/polite/status | jq '.statuses[] | {context, status}'
```

Red: `failure`. Look at the pull request on the web page: the result is there, with a link to the
output of the failed step.

```quiz
The pipeline of a pull request is red. What do you do?
- [x] Read the output of the failed step, fix it in the same branch and push again
- [ ] Close the pull request and open a new one
- [ ] Delete the test
> Every new commit in the branch starts the pipeline again, and the pull request shows the newest
> result.
```

## Red must not be mergeable

So far the red mark is only advice: the button to merge still works. **Branch protection** turns it
into a rule. On the web page it is under **Settings → Branches → Add New Rule**:

- **Protected branch name**: `main`
- **Disable Push**: changes only come in through pull requests
- **Enable Status Check** with a pattern such as `ci / *`: the checks that have to be green

The pattern is compared with the names you saw above. If it matches nothing, the server waits for a
check that never comes, and nothing can be merged at all.

```quiz
You protect `main` with the status check `tests`, but the check is called `ci / test (pull_request)`.
What happens?
- [x] Nothing can be merged, not even green pull requests
- [ ] Everything can be merged
- [ ] The server renames the check
```

## The same on GitHub

The file you wrote works on GitHub as it is. What is different there:

- GitHub gives you its own runners for `ubuntu-latest`, a fresh VM for every job.
- For a pull request, GitHub tests the **merged** result of your branch and `main`. Gitea tests your
  branch; so bring the newest `main` into it first.
- The protection is under **Settings → Rules → Rulesets**, and the check is called just `test`.

Would you like to try? Create an empty repository on github.com and push your finished `~/hello`
there. The lab doesn't need it and doesn't check it.

## Clean up

```run
curl -s -X DELETE -u learner:learner-devlab http://ci:3000/api/v1/repos/learner/practice
```

```run
cd ~ && rm -rf ~/practice
```

Now switch to **Practice**: the greeting app waits for its first pipeline, and Nodira for an answer.
