Putting a new version online is the riskiest thing most teams do every week. A Deployment does it
step by step: it starts a pod with the new version, waits until that pod is **ready**, stops an old
one, and so on. In this lesson you roll out changes, watch one go wrong, and go back. The practice
uses the app `demo` from `~/practice/demo.yaml`, so the real task stays untouched.

Press **Run it** to try each command in the terminal on the right.

## Start the practice app

```run
kubectl apply -f ~/practice/demo.yaml
```

```run
kubectl rollout status deployment/demo
```

`rollout status` waits until the new state is complete. The file sets a variable `COLOR` in the pods.
Changing it stands for "a new version" here:

```run
grep -A 1 COLOR ~/practice/demo.yaml
```

## Roll out a change

Change the file and apply it. You would use `nano`; `sed` does the same edit in one line:

```run
sed -i 's/blue/green/' ~/practice/demo.yaml
```

```run
kubectl apply -f ~/practice/demo.yaml && kubectl rollout status deployment/demo
```

The output shows it going step by step. Look at what was created:

```run
kubectl get replicasets -l app=demo
```

There are two ReplicaSets now: the old one with 0 pods and the new one with 2. Every change of the
pod template gets its own ReplicaSet. The old ones stay, empty, so that you can go back.

```quiz
What starts a rollout?
- [x] A change in the Deployment's pod `template`, for example a new image
- [ ] Every `kubectl apply`, also without a change
- [ ] Changing `replicas`
> More replicas just means more pods of the same version; there is nothing to roll out.
```

## Ready or not

How does Kubernetes know that a new pod works? By its **readiness probe**. This one asks nginx for
the page `/` every 2 seconds:

```run
kubectl get deployment demo -o yaml | grep -A 9 'readinessProbe:$'
```

A pod whose probe fails is *not ready*: it gets no traffic from the Service, and the rollout waits
for it. Without a probe, a pod counts as ready the moment its program starts, also when it can't
answer yet.

```quiz
A new pod is `Running` but `READY 0/1`. What does that mean for your users?
- [x] Nothing: a pod that isn't ready gets no traffic
- [ ] They see errors from that pod
- [ ] The whole app is offline
```

## How many at a time?

Two numbers in the Deployment's `strategy` decide how carefully it goes:

| Setting | What it does |
|---|---|
| `maxUnavailable` | How many pods may be missing during the rollout; `0` = never fewer than `replicas` |
| `maxSurge` | How many pods may be started on top of `replicas` |

The default for both is 25 %. Ask for the manual, it says where they belong in the file:

```run
kubectl explain deployment.spec.strategy.rollingUpdate
```

```quiz
You have 3 replicas and want 3 ready pods at every moment of a rollout. What do you set?
- [x] `maxUnavailable: 0` and `maxSurge: 1`
- [ ] `maxUnavailable: 1` and `maxSurge: 0`
- [ ] `replicas: 0`, then `replicas: 3`
> An old pod is then only stopped after an extra new one has become ready. Both can't be 0: nothing could move.
```

## When it goes wrong

Now a change that can't work: a probe for a port where nothing listens.

```run
sed -i 's/port: 80$/port: 81/' ~/practice/demo.yaml
```

```run
kubectl apply -f ~/practice/demo.yaml
```

Always wait with a time limit; without one, this would wait for ten minutes. It ends with an error,
as it should:

```run
kubectl rollout status deployment/demo --timeout=15s || echo "the rollout hangs"
```

```run
kubectl get pods -l app=demo
```

The old pods still work, and one new pod is stuck at `0/1`. `describe` tells why, in the Events:

```run
kubectl describe pod -l app=demo | grep -i 'readiness probe failed' | tail -n 1
```

```quiz
A rollout hangs because the new version never gets ready. What is the state of your app?
- [x] The old pods keep running and answering
- [ ] It is offline until you fix the new version
- [ ] Kubernetes has already gone back to the old version by itself
> Kubernetes stops and waits. Going back is your decision.
```

## Go back

Every rollout has a **revision** number:

```run
kubectl rollout history deployment/demo
```

```run
kubectl rollout history deployment/demo --revision=2
```

`rollout undo` returns to the revision before the current one (`--to-revision=N` to any other):

```run
kubectl rollout undo deployment/demo
```

```run
kubectl rollout status deployment/demo && kubectl rollout history deployment/demo
```

The old revision 2 is now the newest, so it got a new number. `undo` also warned you: your **file**
still has the broken change. The next `kubectl apply` would bring it back. So after an emergency
`undo`, fix the file:

```run
sed -i 's/port: 81$/port: 80/' ~/practice/demo.yaml && kubectl apply -f ~/practice/demo.yaml
```

```quiz
After `kubectl rollout undo`, what is still wrong?
- [x] The YAML file still describes the broken version
- [ ] The old pods have to be started by hand
- [ ] Nothing, `undo` also changes the file
```

## Clean up

```run
kubectl delete -f ~/practice/demo.yaml
```

Now switch to **Practice**: one good version, one bad version, and customers who must not notice.
