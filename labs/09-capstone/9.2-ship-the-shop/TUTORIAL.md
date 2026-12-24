You know all the parts by now: tests, images, scans, encrypted secrets, a login with few rights. In this
lesson you see what makes a **delivery pipeline** out of them: each step can stop the way, and if the last one
fails, there is a way back. You practise with a small kiosk in a namespace of its own, so the real task stays
untouched.

Press **Run it** to try each command in the terminal.

## A chain of gates

A pipeline is a row of steps, and each step is a **gate**: only what passes goes on. Here is one in small:

```run
cd ~/practice && cat gates.sh
```

First with a good price:

```run
echo 3 > price.txt; bash gates.sh; echo "exit code: $?"
```

Now somebody makes a mistake:

```run
echo three > price.txt; bash gates.sh; echo "exit code: $?"
```

The test stopped the way. Nothing was built, and the door still has the old price:

```run
cat door.txt
```

How did the script know? By the **exit code**: a number that every program gives back at its end. `0` means
"fine", everything else means "failed". A pipeline works the same way: a step with an exit code other than 0 is
red, and the steps after it don't run. No program needs to know the others.

So the easiest way to break a gate is to hide its exit code:

```run
grep -qx '[0-9][0-9]*' price.txt || true; echo "exit code: $?"
```

`|| true` means "if that failed, say that it's fine". The gate still stands there, but it is open for everybody.

```quiz
In a pipeline, the step "push the image" comes before the step "scan the image". The scan is red. Where is the image?
- [ ] Nowhere, the pipeline is red
- [x] In the registry: everybody can already use it
- [ ] In the registry, but locked
> Red only stops what comes later. The order of the gates decides what they protect.
```

## A scanner as a gate

Trivy knows which packages have holes. This image is old:

```run
trivy image --pkg-types os --severity HIGH,CRITICAL --ignore-unfixed alpine:3.18.0; echo "exit code: $?"
```

A table full of holes, and the exit code is 0. For Trivy, "I have found something" is no failure: it did its work. In
a pipeline this step would be green. One option changes that:

```run
trivy image --quiet --pkg-types os --severity HIGH,CRITICAL --ignore-unfixed --exit-code 1 alpine:3.18.0 > /dev/null; echo "exit code: $?"
```

| Option | Meaning |
|---|---|
| `--exit-code 1` | End with 1 if something was found: this makes the gate |
| `--severity HIGH,CRITICAL` | Only the bad ones. A list, with commas |
| `--ignore-unfixed` | Leave out holes that nobody has fixed yet: you could do nothing about them |
| `--pkg-types os` | Only the packages of the system, not the libraries of the program |

The last option is a compromise. An image has two kinds of software in it: the packages of the system (here Alpine or
Ubuntu), and the libraries that your program brings along. For Java, Trivy would need a second, very large database,
which this VM doesn't have. So the gate looks only at the first kind, and somebody has to know that.

```quiz
The scan with `--pkg-types os` is green. What do you know?
- [ ] The image has no holes
- [x] The system packages have no known HIGH or CRITICAL hole with a fix
- [ ] The libraries of the program are fine
> Know what your gate looks at. The rest needs another gate.
```

## The kiosk, and who may change it

Now something that runs. This file has a Deployment and a login for the one who delivers it:

```run
kubectl apply -f kiosk.yaml && kubectl -n kiosk rollout status deployment/kiosk --timeout=60s
```

The login is the ServiceAccount `courier`. What may it do? You don't have to guess, and you don't have to try. Ask the
cluster:

```run
kubectl -n kiosk auth can-i patch deployments --as=system:serviceaccount:kiosk:courier
```

```run
kubectl -n kiosk auth can-i get secrets --as=system:serviceaccount:kiosk:courier || echo "good"
```

And may it touch other namespaces?

```run
kubectl -n default auth can-i patch deployments --as=system:serviceaccount:kiosk:courier || echo "good"
```

Now compare with yourself:

```run
kubectl auth can-i '*' '*'
```

You may do everything, everywhere. That is why your own login doesn't belong into a pipeline.

```quiz
The pipeline gets the administrator's login, "only until it works". What is wrong with that?
- [ ] It doesn't work
- [x] A mistake in the pipeline can then hit every namespace, and so can everybody who may change the workflow
- [ ] Nothing, if the login is a secret
> A secret hides the login. It doesn't make it smaller.
```

## A login with an end date

A token of a ServiceAccount is like a ticket. `kubectl create token` makes one, and `--duration` says how long it
is good. A token has three parts with dots between them, and the middle one is readable for everybody. So let us
look when it ends, without printing the token itself:

```run
kubectl -n kiosk create token courier --duration=1h | jq -Rr 'split(".")[1] | gsub("-"; "+") | gsub("_"; "/") | @base64d | fromjson | .sub, (.exp | todate)'; date -u
```

Who it is, and when it ends: in one hour. After that, the cluster refuses it. Nobody has to remember to delete it, and a
token that somebody finds in an old backup is worth nothing.

A program needs more than the token: it must also know where the cluster is, and by which certificate it recognises
it. All of that is in your **kubeconfig**. So take yours, and exchange only the login:

```run
(umask 077; kubectl config view --raw --minify -o json | jq --rawfile token <(kubectl -n kiosk create token courier --duration=1h) '.users[0].user = {token: ($token | rtrimstr("\n"))}' > courier.kubeconfig)
```

`umask 077` means: only you can read the new file. Who are you with it?

```run
kubectl --kubeconfig courier.kubeconfig auth whoami
```

```run
kubectl --kubeconfig courier.kubeconfig -n kiosk get secrets || echo "refused, as it should be"
```

What happens when the 30 days of a real pipeline are over? The pipeline turns red with `Unauthorized`, and somebody makes a new
token. Better that than a login that nobody has looked at for five years. Write the date into your calendar.

```quiz
Your pipeline worked for a month. Today every deploy says "Unauthorized". What do you check first?
- [ ] The Dockerfile
- [x] The end date of the token
- [ ] The number of replicas
```

## rollout status: did it work?

From now on you are the courier, as a pipeline would be. Bring version 2:

```run
export KUBECONFIG=~/practice/courier.kubeconfig; kubectl -n kiosk set env deployment/kiosk VERSION=2; echo "exit code: $?"
```

(`export` counts until you close this terminal or take it back: from here on, every `kubectl` in it works as the
courier. The last step takes it back.)

Exit code 0, at once. But the new pods have only just begun to start! `set env`, `set image` and `apply` hand in a
wish, and don't wait. This command waits:

```run
kubectl -n kiosk rollout status deployment/kiosk --timeout=60s; echo "exit code: $?"
```

Now a version whose door is stuck. It starts, but it never says "ready":

```run
kubectl -n kiosk set env deployment/kiosk VERSION=3 DOOR=stuck
```

```run
kubectl -n kiosk rollout status deployment/kiosk --timeout=15s; echo "exit code: $?"
```

`timed out`, and exit code 1. This is the gate at the end of the way. But in the cluster, the time is not over: the
Deployment still wants version 3. Look at it, as the administrator (the courier may not see pods):

```run
KUBECONFIG=~/.kube/config kubectl -n kiosk get pods
```

One new pod with `0/1`, and **two old ones that still work**. No customer has noticed anything. Two lines in the
Deployment do this: with `maxUnavailable: 0`, no old pod goes before a new one is ready, and the `readinessProbe`
decides what "ready" means.

```quiz
A Deployment has no `readinessProbe`. The new version starts, but answers every request with an error. What does `rollout status` say?
- [x] Successfully rolled out
- [ ] Timed out
- [ ] It counts the errors
> Without a probe, "the program runs" is all that Kubernetes knows. The old, good pods are gone then.
```

## rollout undo: the way back

Leave it like this, and the next one who looks finds a Deployment that has been stuck for days. Go back:

```run
kubectl -n kiosk rollout undo deployment/kiosk && kubectl -n kiosk rollout status deployment/kiosk --timeout=60s
```

```run
kubectl -n kiosk set env deployment/kiosk --list
```

Version 2 again, and `DOOR` is gone. Kubernetes keeps the last versions of a Deployment (as ReplicaSets), and `undo` takes the
one before. In a pipeline, both commands belong together:

~~~bash
if ! kubectl -n kiosk rollout status deployment/kiosk --timeout=15s; then
  kubectl -n kiosk rollout undo deployment/kiosk
  exit 1
fi
~~~

The last line is easy to forget. `undo` works well, so its exit code is 0, and the run would be green. Everybody would believe
that version 3 is live. The way back is no success: the run has to be **red**.

`undo` goes back **one change** of the Deployment. If a deploy changes it twice, for example with `apply` and then with
`set image`, `undo` stops in the middle. So change it only once per deploy.

There is another way: bring the manifests of the last good version again. That is a little more work, but it also brings
back what is not in the Deployment, a Service for example. Then note which image runs **before** you deploy. "The commit
before" is not enough: perhaps its run was red, and it was never live.

```quiz
The pipeline has gone back to the old version and is green. What is the problem?
- [ ] There is none, the shop works
- [x] Nobody hears that the new version isn't live
- [ ] The next push will fail
```

## What undo can't bring back

`rollout undo` changes a Deployment. It doesn't touch data. Imagine that version 3 of a shop starts like this:

| Step | What happens |
|---|---|
| 1 | Version 3 starts and renames the column `price` to `price_cents` |
| 2 | Version 3 never gets ready |
| 3 | `rollout undo`: version 2 is back |
| 4 | Version 2 asks for the column `price`, and it isn't there any more |

It gets worse: during a rollout, both versions work at the same time, with one database. So the change breaks version 2
already in step 1.

The way out is to change a database in small steps, each of which the old version survives. First **add** the new column, and
fill both. When nobody uses the old one any more, days later, take it away. This has a name: **expand and contract**. The
shop's own changes are in `src/main/resources/db/migration`, in files with numbers. A file that has run once is never changed
again; there is only a next one.

```quiz
A new version needs another name for a column. What is safe?
- [ ] Rename it, and trust in `rollout undo`
- [ ] Stop the shop at night, and rename it then
- [x] Add a new column, let both live for a while, and remove the old one in a later version
```

## A secret on its way

One gate is left, and it works in the other direction: the password must **not** get out. In lab 8.7 you encrypted a
Secret with SOPS and committed it. In the pipeline, it has to be opened for a moment:

| In the pipeline | What happens |
|---|---|
| `sops decrypt secret.yaml` | The open text is in the log, for everybody |
| `sops decrypt secret.yaml > open.yaml` | It lies in a file. Does somebody copy that file into an image? |
| `sops decrypt secret.yaml` with a pipe to `kubectl apply -f -` | It goes straight on. `-f -` means: read what comes through the pipe |

Gitea replaces its own secrets in a log by `***`, but only where the value stands exactly as it was stored. A part of
it, the same in base64, or what SOPS has decrypted: all that would be readable. So don't rely on it, and never
print a secret.

```quiz
Why is it fine that `kubectl apply` prints `secret/shop-db configured` into the log?
- [ ] It isn't, the log must be empty
- [x] It names the Secret, not what is in it
- [ ] Gitea replaces it with ***
```

## Clean up

You are still the courier in this terminal. Become yourself again, and take the kiosk away:

```run
unset KUBECONFIG; rm -f ~/practice/courier.kubeconfig; kubectl delete namespace kiosk; cd ~
```

Now switch to **Practice**: the shop has tests, and a long way to go to its customers.
