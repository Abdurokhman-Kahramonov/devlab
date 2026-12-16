A pipeline is a chain, and a chain breaks at its weakest link. This short lesson is your map for the
boss: follow **one push** from the beginning and stop at the first link that isn't right. The practice
is in `~/practice` and the repository `learner/practice`, so the real task stays untouched.

Press **Run it** to try each command in the terminal on the right.

## Always the same questions

| Question | Where to look |
|---|---|
| 1. Did a run start? | **Actions** on the web page; the part `on:` of the workflow |
| 2. Did somebody do it? | The state *Waiting*; `systemctl status` of the runner |
| 3. Which step failed, and what were its last words? | The log of the first red job |
| 4. Is green really green? | The exit code of every step |
| 5. Did it arrive? | The registry, then `kubectl get pods` and `kubectl describe pod` |

After each repair, push again and start from the top. A fault further along the chain only shows
when the ones before it are gone.

## No run at all

```run
cd ~/practice && mkdir -p .github/workflows && mv ci.yml .github/workflows/
```

```run
git init -q && git add . && git commit -qm "A suspicious pipeline" && git push -q http://ci:3000/learner/practice main
```

```run
sleep 4; curl -s -u learner:learner-devlab http://ci:3000/api/v1/repos/learner/practice/actions/runs | jq .total_count
```

Zero runs, and no error anywhere. That is the nasty thing about this fault: **a pipeline that never
starts can't complain**. When does it want to run?

```run
grep -A 3 '^on:' .github/workflows/ci.yml
```

It waits for a branch that doesn't exist. Repair it:

```run
sed -i 's/release/main/' .github/workflows/ci.yml && git commit -qam "Run on main" && git push -q http://ci:3000/learner/practice main
```

```quiz
You push, and no run appears. What do you read first?
- [x] The part `on:` of the workflow
- [ ] The log of the last run
- [ ] The log of the runner
```

## Green, but wrong

```run
sleep 10; curl -s http://ci:3000/api/v1/repos/learner/practice/commits/main/status | jq '.statuses[] | {context, status}'
```

`success`. And now the same test by hand:

```run
./test.sh || echo "exit code $?"
```

It fails! So why is the pipeline green? Look at the step:

```run
grep test.sh .github/workflows/ci.yml
```

The result of `A | B` is the result of **B**, and `tee` always works. These all hide an error:

| Ending | Why |
|---|---|
| `… \| tee file` | Only the last command of the pipe counts, unless the shell runs with `pipefail` |
| `… \|\| true` | "or else: fine" |
| `…; echo done` | Only the last command counts |
| `continue-on-error: true` | The step may fail |

```run
sed -i 's/ | tee result.txt//' .github/workflows/ci.yml && git commit -qam "Let the test count" && git push -q http://ci:3000/learner/practice main
```

```run
sleep 10; curl -s http://ci:3000/api/v1/repos/learner/practice/commits/main/status | jq '.statuses[] | {context, status}'
```

Red at last. A red pipeline you can trust is worth more than a green one you can't.

```quiz
A step is `run: ./test.sh || true`. The test fails. What is the result?
- [x] The step is green
- [ ] The step is red
- [ ] The step is skipped
```

## It says "unauthorized"

A secret is a copy. If the token behind it is deleted or too old, the secret still looks fine, and
nobody can read it to compare. The server answers the same for a wrong and for a deleted token. So
don't guess: create a new token and store it again.

## It is green, and nothing changed

The pipeline has done its part; ask the cluster. `kubectl get pods` shows a new pod that doesn't get
ready, `kubectl describe pod` says why, and the last lines are the Events. Compare the **image name**
it wants with the names in the registry, letter by letter.

```quiz
The rollout never finishes, and the new pod is in `ImagePullBackOff`. What do you compare?
- [x] The image name in the pod with the names in the registry
- [ ] The passwords of the database
- [ ] The size of the nodes
```

## Clean up

```run
curl -s -X DELETE -u learner:learner-devlab http://ci:3000/api/v1/repos/learner/practice
```

```run
cd ~ && rm -rf ~/practice
```

Now switch to **Practice**. Four faults, one push at a time.
