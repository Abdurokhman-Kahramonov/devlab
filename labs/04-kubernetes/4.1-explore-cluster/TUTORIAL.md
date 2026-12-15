**Kubernetes** runs containers on a group of machines. You tell it what you want ("three copies of
this app"), and it picks machines, starts the containers and starts them again when they die. In
this lesson you look around a small cluster with its command-line tool, **`kubectl`**: nodes,
namespaces, pods, logs and labels. The practice uses a pod named `demo`, so the real task stays
untouched.

Press **Run it** to try each command in the terminal on the right. If `kubectl` says *connection
refused*, the cluster is still starting after the VM did: wait half a minute and try again.

## Nodes: the machines

A **cluster** is a group of machines called **nodes**. Ask for the list:

```run
kubectl get nodes
```

One node has the role `control-plane`: it runs the Kubernetes API, the scheduler and the cluster's
database. The nodes without a role are **workers** that run your apps. (In this small cluster the
control plane may run apps too.)

Every `kubectl get` takes `-o wide` for more columns:

```run
kubectl get nodes -o wide
```

In real life each node is its own server. Here they are three Docker containers on one VM, made by
a tool named **k3d**; Kubernetes itself doesn't know the difference.

```quiz
What does the control plane do?
- [x] It runs the Kubernetes API and decides which node runs what
- [ ] It is a spare worker that only runs when another one fails
- [ ] It stores the container images
> You never talk to the workers directly: `kubectl` talks to the control plane, and that does the rest.
```

## Pods: the running things

The smallest thing Kubernetes runs is a **pod**: one container, or a few that belong together,
with its own IP address. Start one from the `alpine` image:

```run
kubectl run demo --image=alpine:3.25 --command -- sh -c 'echo "demo started"; exec sleep infinity'
```

```run
kubectl wait --for=condition=Ready pod/demo --timeout=60s
```

```run
kubectl get pods
```

`READY 1/1` means one of one containers is ready. While Kubernetes fetches the image, the status is
`ContainerCreating`; `kubectl wait` waited for that to pass. Which node did Kubernetes pick? Look at the `NODE` column:

```run
kubectl get pods -o wide
```

```quiz
What is a pod?
- [x] One container, or a few that belong together, with its own IP address
- [ ] Another word for a node
- [ ] A folder for images
```

## Namespaces: folders for pods

A cluster is shared, so things are grouped into **namespaces**:

```run
kubectl get namespaces
```

Without any option, `kubectl` looks only at the namespace `default`. `-n` picks another one. The
parts of Kubernetes itself live in `kube-system`:

```run
kubectl get pods -n kube-system
```

`coredns` answers DNS names inside the cluster, `traefik` receives web traffic, `metrics-server`
measures CPU and memory. `-A` (all namespaces) shows everything at once, with the namespace in the
first column:

```run
kubectl get pods -A
```

```quiz
A colleague's pod doesn't show up in `kubectl get pods`, but it is running. Why?
- [x] It is in another namespace; add `-n NAMESPACE` or `-A`
- [ ] Only the person who started a pod can see it
- [ ] Pods are hidden while they run
```

## Logs and details

`kubectl logs` prints what a pod's program wrote, like `docker logs`:

```run
kubectl logs demo
```

For a pod in another namespace, add `-n` here as well:

```run
kubectl logs -n kube-system deploy/coredns --tail=3
```

`kubectl describe` tells a thing's whole story: image, node, IP address and, at the bottom,
**Events**, what Kubernetes did with it. It is the first command to reach for when a pod doesn't
start.

```run
kubectl describe pod demo
```

```quiz
A pod doesn't start. Where do you see what Kubernetes tried to do with it?
- [x] In the Events at the end of `kubectl describe pod`
- [ ] In `kubectl get nodes`
- [ ] In `/var/log/syslog` on your laptop
> `logs` shows what the program in the container printed; `describe` shows what happened around it.
```

## Labels and annotations

**Labels** are small key=value tags on things, made for searching. `kubectl run` already added one:

```run
kubectl get pods --show-labels
```

Add your own, then use `-l` to search for it:

```run
kubectl label pod demo team=tea
```

```run
kubectl get pods -A -l team=tea
```

**Annotations** are key=value too, but for notes that nobody searches by: a ticket number, a
contact person. `get` doesn't show them; `describe` does, near the top:

```run
kubectl annotate pod demo contact=anna
```

```run
kubectl describe pod demo | head -n 12
```

```quiz
You want all pods of the shop, in every namespace. Which command?
- [x] `kubectl get pods -A -l app=shop`
- [ ] `kubectl get pods -n app=shop`
- [ ] `kubectl describe annotations shop`
> `-l` filters by label. You can't filter by annotation.
```

## Clean up

`kubectl delete` removes a thing. A pod you started with `kubectl run` is then gone for good
(nothing watches over it; that changes in the next lab):

```run
kubectl delete pod demo
```

You will type `kubectl` a lot. **Tab** completes commands and names, also pod names, and `k` is a
short form of `kubectl` on this VM: `k get pods -A`.

Now switch to **Practice** and find out what the contractor left behind.
