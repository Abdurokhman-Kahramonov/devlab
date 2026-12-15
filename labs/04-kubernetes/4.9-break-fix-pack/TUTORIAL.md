When something doesn't run, Kubernetes nearly always knows why. You only have to ask in the right
place. This short lesson is your map for the boss: one way to go from "it's broken" to the cause.
The practice uses two broken pods, `demo-crash` and `demo-pending`, so the real task stays untouched.

Press **Run it** to try each command in the terminal on the right.

## Always the same four questions

| Question | Command |
|---|---|
| 1. What state is it in? | `kubectl get pods` |
| 2. What did Kubernetes try? | `kubectl describe pod NAME`, the **Events** at the end |
| 3. What did the program say? | `kubectl logs NAME`, after a crash with `--previous` |
| 4. Is the way to it right? | `kubectl describe service NAME`, the **Endpoints** |

Go through them in this order, and change nothing until you know the cause.

```run
kubectl apply -f ~/practice/demo.yaml
```

```run
sleep 12; kubectl get pods
```

```quiz
What do you do first when an app doesn't run?
- [x] Look at the state of its pods
- [ ] Delete the pods and hope
- [ ] Create the cluster again
```

## The program ends: CrashLoopBackOff

`demo-crash` starts, ends with an error and is started again, each time after a longer break. So
the image and the node are fine, and the reason is in the program's own words:

```run
kubectl logs demo-crash
```

If a new try is already running, its log may still be empty. `--previous` shows the log of the try
before it:

```run
kubectl logs demo-crash --previous || echo "no earlier try yet"
```

Java programs print long errors. Look at the **last** `Caused by:` line first, it is closest to the
real reason.

```quiz
A pod is in `CrashLoopBackOff`. Where is the reason most likely?
- [x] In `kubectl logs --previous`
- [ ] In the Service
- [ ] In `kubectl get nodes`
```

## It never starts: Pending

`demo-pending` has no log, because it never ran. Here the Events help:

```run
kubectl describe pod demo-pending | tail -n 5
```

The scheduler looked at all three nodes and says for each group why it doesn't fit: here the pod
wants a node with a label that no node has. The other usual reason is *Insufficient cpu* or
*Insufficient memory*: it **requests** more than any node has left. What does a node have?

```run
kubectl describe node k3d-devlab-agent-0 | grep -A 6 -E '^(Allocatable|Allocated)'
```

```quiz
A pod is `Pending` with `Insufficient memory`. What does that mean?
- [x] It requests more memory than any node has free
- [ ] It used too much memory and was killed
- [ ] The VM is out of disk space
> Killed for using too much looks different: `OOMKilled` and a restart.
```

## The image doesn't come: ImagePullBackOff

Name, tag or registry is wrong, or a login is missing. The Events show the exact name that was
tried. What a registry really has, you can ask it:

```run
curl -s http://localhost:5000/v2/_catalog
```

```run
curl -s http://localhost:5000/v2/hello/tags/list
```

```quiz
A pod shows `ImagePullBackOff`. Does restarting it help?
- [x] No, the name of the image has to be corrected
- [ ] Yes, after a few tries
- [ ] Only on another node
```

## All pods fine, still no answer

Then the fault is on the way to them. A Service finds its pods by label; if the labels don't match
exactly, it has no endpoints. Ask for both sides:

```run
kubectl describe service kubernetes | grep -E 'Selector|Endpoints'
```

```run
kubectl get pods --show-labels
```

```quiz
All pods are `1/1 Running`, but the Service doesn't answer. What do you compare?
- [x] The Service's selector with the labels of the pods
- [ ] The names of the pods with the name of the Service
- [ ] The images of the pods
```

## Clean up

```run
kubectl delete -f ~/practice/demo.yaml --grace-period=1
```

Now switch to **Practice**. All of it happens in the namespace `prod`, so don't forget `-n prod`.
Good luck!
