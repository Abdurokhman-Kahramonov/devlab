In the last lab a deleted pod was gone for good. In real clusters almost nobody starts pods by
hand: they write down what should run in a **YAML file**, and a **Deployment** keeps it running. In
this lesson you create one, see it heal itself, and put a **Service** in front so others can reach
it. The practice uses the name `demo` and the folder `~/practice`, so the real task stays
untouched.

Press **Run it** to try each command in the terminal on the right.

## From command to file

Kubernetes things are described in YAML. `kubectl` can write a first version for you:
`--dry-run=client -o yaml` prints it and creates nothing.

```run
mkdir -p ~/practice && cd ~/practice
```

```run
kubectl create deployment demo --image=nginx:1.30-alpine --replicas=2 --dry-run=client -o yaml > demo.yaml
```

```run
cat demo.yaml
```

Every file has the same four parts:

| Part | Meaning |
|---|---|
| `apiVersion`, `kind` | What sort of thing this is |
| `metadata` | Its name and labels |
| `spec` | What you want |
| `status` | What is true right now; Kubernetes fills this in, you never write it |

In the `spec` of a Deployment, `replicas` is the number of copies and `template` describes one pod.

```quiz
What does `--dry-run=client -o yaml` do?
- [x] It prints the YAML and creates nothing
- [ ] It creates the Deployment, then deletes it
- [ ] It tests whether the app works
```

## Apply it

`kubectl apply` sends the file to the cluster. The cluster then works until reality looks like the
file:

```run
kubectl apply -f demo.yaml
```

```run
kubectl rollout status deployment/demo
```

```run
kubectl get deployments,replicasets,pods
```

Three kinds of things appear: the **Deployment** you asked for, a **ReplicaSet** it made (its job is
to keep exactly this many pods), and the pods, with generated names.

Change the file and apply it again, and only the difference is done. `sed` changes the number here;
you would use `nano`:

```run
sed -i 's/replicas: 2/replicas: 3/' demo.yaml
```

`kubectl diff` shows what would change, before you do it. Like `diff`, it ends with an error code when
there are differences, which is handy in scripts:

```run
kubectl diff -f demo.yaml || echo "the file and the cluster differ"
```

```run
kubectl apply -f demo.yaml
```

```quiz
You want 5 copies instead of 3, and the file should stay the truth. What do you do?
- [x] Change `replicas` in the file and `kubectl apply -f` it
- [ ] Start two more pods with `kubectl run`
- [ ] Apply the same file twice
> `kubectl scale` works too, but then the file says something else than the cluster.
```

## It heals itself

Delete all its pods and look right away:

```run
kubectl delete pod -l app=demo --wait=false
```

```run
kubectl get pods -l app=demo
```

New pods are already there, with new names. You didn't change what you want (three pods), so the
ReplicaSet made three again. The same happens when a whole node fails. `kubectl get pods -w` keeps
watching and prints every change; **Ctrl+C** ends it.

```quiz
You delete a pod of a Deployment. What happens?
- [x] A new pod with a new name replaces it
- [ ] The same pod starts again with the same name
- [ ] The Deployment now wants one pod less
> To get rid of the pods, delete the Deployment (or set `replicas: 0`).
```

## Requests and limits

Each container should say how much it needs:

| Setting | What it does |
|---|---|
| `resources.requests` | Reserved for the container; the scheduler only picks a node that has this much left |
| `resources.limits` | The most it may use; over the memory limit, the container is killed and restarted |

CPU is counted in thousandths of a core: `50m` is 5 % of one. Memory uses `Mi` (megabytes) and
`Gi`. `kubectl explain` is the manual for every field:

```run
kubectl explain deployment.spec.template.spec.containers.resources
```

```quiz
A container has the memory limit `64Mi` and needs more. What happens?
- [x] It is killed and started again
- [ ] It gets more memory from the node
- [ ] It becomes slower
> Too much **CPU** only makes a container slower. Too much **memory** kills it.
```

## A Service: one address for many pods

Pods come and go, and each has its own IP address. A **Service** is one fixed name and address in
front of them. `kubectl expose` creates one (here too, `--dry-run=client -o yaml` would print it):

```run
kubectl expose deployment demo --port=80 --target-port=80
```

`--port` is the Service's port, `--target-port` the port the app listens on. They are often
different.

```run
kubectl describe service demo
```

Two lines matter. `Selector: app=demo` is how the Service finds its pods: **by label**, not by
name. `Endpoints` are the addresses it found. No endpoints means the selector matches no ready pod;
that is the most common Service mistake.

```quiz
`kubectl describe service shop` shows no `Endpoints`. What do you check first?
- [x] Whether the Service's selector is the same as the pods' label
- [ ] Whether the VM has a firewall
- [ ] Whether the image is too big
```

## Talk to it from inside

The address of a `ClusterIP` Service (the normal type) only works **inside** the cluster. So ask
from a pod. Its name works as a host name, because the cluster has its own DNS:

```run
kubectl run client --image=alpine:3.25 --command -- sleep 600
```

```run
kubectl wait --for=condition=Ready pod/client
```

```run
kubectl exec client -- wget -qO- http://demo/ | head -n 4
```

`kubectl exec POD -- COMMAND` runs a command in a pod, like `docker exec`. From another namespace
the name would be `demo.default`. Letting the outside world in is lab 4.7.

```quiz
Where does `http://demo/` work?
- [x] In pods of the same namespace
- [ ] In the browser on your laptop
- [ ] Everywhere on the internet
```

## Clean up

Delete by file, and the rest by name:

```run
kubectl delete -f demo.yaml
```

```run
kubectl delete service/demo pod/client --grace-period=1
```

```run
cd ~ && rm -r ~/practice
```

Now switch to **Practice** and give `hello` a home. Your files go into `~/k8s/`.
