# Explore a Kubernetes cluster

Acme Tea Co. has outgrown one Docker server. A contractor set up a small **Kubernetes** cluster
on the VM `k8s` and left without a handover. Nobody knows what runs on it. Your first job: look
around, write down what you find, and prove that you can run something yourself.

Two things are known from old emails:
- one of the running pods printed a **token** (it starts with `LOG-`) to its log when it started,
  but nobody remembers in which namespace;
- one pod has the label **`find=me`**. An **annotation** named `locker-code` on that pod holds a
  code.

`kubectl` is already set up for you. Nothing has to be downloaded.

## Your task
1. Write these five lines to `~/answers/cluster.txt`, with the values you found:
   ```
   control-plane=<name of the node that runs the control plane>
   version=<Kubernetes version of the nodes>
   nodes=<number of nodes>
   log-token=<the LOG-… token>
   locker-code=<the code from the annotation>
   ```
2. Run a pod named **`hello`** from the image **`nginx:1.30-alpine`** in the namespace `default`.

## Done when
- `~/answers/cluster.txt` has the right value on each of the five lines.
- The pod `hello` runs in the namespace `default` from `nginx:1.30-alpine` and is ready.

## Commands you'll use
`kubectl get nodes`, `kubectl get pods -A`, `kubectl get namespaces`, `kubectl logs -n …`,
`kubectl get pods -A -l …`, `kubectl describe pod -n …`, `kubectl run`.
