A cluster is usually shared: by teams, by test and production, by apps that don't know each other.
In this lesson you give a group its own **namespace** with limits, and you learn to take a machine
out of service without anybody noticing. The practice uses the namespace `demo-team`, so the real
task stays untouched.

Press **Run it** to try each command in the terminal on the right.

## A namespace per team

```run
kubectl create namespace demo-team
```

```run
kubectl apply -n demo-team -f ~/practice/demo.yaml
```

```run
kubectl get pods -n demo-team -o wide
```

Names only have to be unique **within** a namespace, so every team can have its own `shop`. Services
are found across namespaces as `NAME.NAMESPACE`, for example `http://shop.team-a/`. And deleting a
namespace deletes everything in it.

```quiz
Two teams both have a Service named `web`. How does a pod of team `red` reach the one of team `blue`?
- [x] `http://web.blue/`
- [ ] `http://web/`
- [ ] Not at all; namespaces can't reach each other
> `http://web/` is the one in the pod's own namespace. Namespaces sort things; they don't block network traffic.
```

## A quota for the whole team

A **ResourceQuota** limits what all pods of a namespace may request together:

```run
kubectl create quota demo-quota -n demo-team --hard=pods=3,requests.cpu=100m,requests.memory=128Mi
```

```run
kubectl describe quota demo-quota -n demo-team
```

`Used` already counts the two demo pods. Now ask for five:

```run
kubectl scale deployment demo -n demo-team --replicas=5
```

```run
sleep 3; kubectl get deployment demo -n demo-team
```

It stays at three. The Deployment doesn't complain loudly; the reason is in the events:

```run
kubectl get events -n demo-team | grep -m 1 -i 'exceeded quota'
```

```quiz
A Deployment wants 5 pods, but only 3 exist, and no pod shows an error. Where do you look?
- [x] `kubectl get events` in that namespace
- [ ] `kubectl logs` of the three pods
- [ ] On the node
> The missing pods were never created, so there is no pod to ask.
```

## Defaults for those who forget

With a quota for CPU, each pod **must** say what it requests; otherwise the cluster couldn't count.
A pod without it is refused:

```run
kubectl run forgot -n demo-team --image=alpine:3.25 -- sleep 60 || echo "refused"
```

A **LimitRange** helps: it fills in values for containers that bring none.

```run
kubectl explain limitrange.spec.limits
```

`defaultRequest` becomes the request, `default` the limit. It works at the moment when a pod is
**created**; pods that exist already don't change.

```quiz
You create a LimitRange. What happens to the pods that already run?
- [x] Nothing; only new pods get the defaults
- [ ] They are restarted with the defaults
- [ ] They are deleted
```

## Take a node out of service

Two steps: **cordon** = no new pods on this node; **drain** = cordon, and move the pods that are
there. Try the first one:

```run
kubectl cordon k3d-devlab-agent-0
```

```run
kubectl get nodes
```

`SchedulingDisabled` means that its pods keep running, but no new ones arrive. What would a drain
do? `--dry-run=client` only tells:

```run
kubectl drain k3d-devlab-agent-0 --dry-run=client --ignore-daemonsets --delete-emptydir-data
```

A drain refuses to go on when it isn't sure, and names the option that says "yes, I know":

| Option | Meaning |
|---|---|
| `--ignore-daemonsets` | Pods of a DaemonSet (one on each node) stay; they would come right back |
| `--delete-emptydir-data` | Temporary files of moved pods may be lost |

After the maintenance, the node may work again:

```run
kubectl uncordon k3d-devlab-agent-0
```

```quiz
What is the difference between `cordon` and `drain`?
- [x] `cordon` only keeps new pods away; `drain` also moves the pods that are there
- [ ] `cordon` is for workers, `drain` for the control plane
- [ ] `drain` deletes the node
```

## Not all at once

If all pods of an app sit on the same node, a drain would stop them all together. A
**PodDisruptionBudget** prevents that: "at most one of these pods may be missing". The drain then
waits for a replacement before it takes the next one.

```run
kubectl create poddisruptionbudget demo -n demo-team --selector=app=demo --max-unavailable=1
```

```run
sleep 2; kubectl get poddisruptionbudgets -n demo-team
```

`ALLOWED DISRUPTIONS` is how many pods may go **right now**. (It is 0 here: the Deployment wants
five pods, and the quota only allows three. Nothing more may be missing.)

```quiz
What does a PodDisruptionBudget protect against?
- [x] Planned work, such as draining a node
- [ ] A node that loses power
- [ ] A bug in the app
```

## Clean up

```run
kubectl delete namespace demo-team
```

Now switch to **Practice**: two teams, one careless report, and a technician on the way.
