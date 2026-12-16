The image is in the registry. Now it has to run somewhere, and not everywhere at once: first on
**staging**, a copy of the real thing where a mistake hurts nobody, then in **production**. In this
lesson you look at such a pair, deploy a version from the command line as a pipeline would, and
write a workflow that waits for a person. The practice is in `~/practice`, the repository
`learner/practice` and the namespace `practice`, so the real task stays untouched.

Press **Run it** to try each command in the terminal on the right.

## Two environments

This VM has a small Kubernetes cluster. Two namespaces run the greeting app:

```run
kubectl get deployments -A -l '!k8s-app' -o wide | grep -E 'NAMESPACE|staging|production'
```

```run
curl -s http://staging/ http://production/
```

Both run the same image, named after a commit. That is the whole trick: **build once, promote the
same image**. What you tried on staging is, byte for byte, what production gets.

```quiz
Staging was tested with one image, and for production the pipeline builds a new one from the same
commit. What is the risk?
- [x] The second image can differ, for example through a newer base image, and nobody tested it
- [ ] None, the commit is the same
- [ ] The registry gets full
```

## What a deployment job does

Three commands. Try them in a namespace of your own, with the version that staging runs:

```run
kubectl create namespace practice
```

```run
kubectl -n practice create deployment hello --image=$(kubectl -n staging get deployment hello -o jsonpath='{.spec.template.spec.containers[0].image}')
```

```run
kubectl -n practice rollout status deployment/hello --timeout=60s
```

Deploy a version that doesn't exist:

```run
kubectl -n practice set image deployment/hello hello=ci:3000/acme/hello:nothing
```

`set image` is happy: it only writes down a wish. The next command is the important one, because it
**waits** and has an exit code:

```run
kubectl -n practice rollout status deployment/hello --timeout=10s || echo "the job would fail here"
```

Without `rollout status`, the pipeline would be green and the new version would never start. And
even so, the Deployment now asks for an image that doesn't exist. Better to look **before** changing
anything:

```run
docker manifest inspect --insecure ci:3000/acme/hello:nothing || echo "no such image: stop here"
```

```run
kubectl -n practice rollout undo deployment/hello
```

A last question is worth asking: does the app really **answer**, with the right version? For a few
seconds after a rollout the old pods still get requests, so ask more than once, but not forever:

```run
timeout 30 sh -c 'until curl -fs http://staging/ | grep "Hello from hello"; do sleep 1; done'
```

`until` repeats the question, `timeout` ends it with an error after 30 seconds.

```quiz
A pipeline runs `kubectl set image` and nothing after it. The image has a typing error. What color is
the run?
- [x] Green, because `set image` worked
- [ ] Red, because the pod doesn't start
- [ ] Yellow, until the pod starts
```

## The pipeline's login

Your `kubectl` may do everything in this cluster. A pipeline shouldn't. The secret `KUBECONFIG` of
`acme/hello` holds a login for a **service account** that may change things in `staging` and
`production`, and nowhere else. You can ask Kubernetes what it may do:

```run
kubectl auth can-i update deployments -n production --as system:serviceaccount:staging:pipeline
```

```run
kubectl auth can-i delete nodes --as system:serviceaccount:staging:pipeline || true
```

## A workflow that waits for a person

Deploying to staging can happen by itself. For production many teams want a decision. This workflow
starts only by hand, and asks a question first:

```run
cd ~/practice && cat release.yml
```

| Line | Meaning |
|---|---|
| `workflow_dispatch` | A person starts it, with a button or a command |
| `inputs` | What the person has to fill in |
| `${{ inputs.version }}` | The answer |
| `${{ github.actor }}` | Who it was |

Why does the answer go through `env` instead of straight into the command? The server puts
`${{ … }}` into the script **before** the shell sees it. Somebody could type `1; rm -rf ~` as a
version. As an environment variable in quotes it stays a text.

```run
mkdir -p .github/workflows && mv release.yml .github/workflows/
```

```run
git init -q && git add . && git commit -qm "Release by hand" && git push -q http://ci:3000/learner/practice main
```

On the web page: **Actions → release.yml → Run workflow**. The same from the command line:

```run
curl -s -u learner:learner-devlab -H 'Content-Type: application/json' -d '{"ref":"main","inputs":{"version":"1.4"}}' http://ci:3000/api/v1/repos/learner/practice/actions/workflows/release.yml/dispatches
```

```run
sleep 8; curl -s -u learner:learner-devlab http://ci:3000/api/v1/repos/learner/practice/actions/runs | jq '.workflow_runs[] | {display_title, event, conclusion}'
```

The list of runs is now a diary: who released which version, and when.

```quiz
What is wrong with `run: ./deploy.sh ${{ inputs.version }}`?
- [x] The input is pasted into the script, so it can contain commands
- [ ] Inputs only work in `if:`
- [ ] Nothing
```

## The same on GitHub

- GitHub has **environments**: a job with `environment: production` can wait until a chosen person
  presses *Approve*, and has its own secrets. For private repositories this needs a paid plan.
  Gitea ignores the line, so here the second workflow is the approval.
- Here, staging and production share one login, so any workflow in the repository *could* deploy to
  production. The approval is an agreement, not a lock. Real teams give production its own login, and
  with an environment's secrets only the approved job gets it.
- The button is the same: **Actions → workflow → Run workflow**.
- `concurrency: production` makes sure that two people don't deploy at the same moment. It works in
  both.

## Clean up

```run
kubectl delete namespace practice
```

```run
curl -s -X DELETE -u learner:learner-devlab http://ci:3000/api/v1/repos/learner/practice
```

```run
cd ~ && rm -rf ~/practice
```

Now switch to **Practice** and build the road to production.
