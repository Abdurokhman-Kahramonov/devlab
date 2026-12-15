# Deploy an app and give it an address

A pod started by hand is gone when its machine fails. Acme Tea Co. wants its small greeting app,
`hello`, to survive that: **three copies**, replaced automatically, behind **one address** that
other apps in the cluster can use.

The image is `registry.localhost:5000/hello:1.0`, in the VM's own registry (you met registries in
lab 3.7). The app listens on port **8080**; `GET /` answers with its version and the name of the
pod that answered.

## Your task
Write YAML files in **`~/k8s/`** (one or two files, names ending in `.yaml`) and apply them, in the
namespace `default`:

1. A **Deployment** named **`hello`**:
   - **3** replicas of the image `registry.localhost:5000/hello:1.0`;
   - its pods have the label **`app: hello`**;
   - the container **requests** `50m` CPU and `32Mi` memory, and has a memory **limit** of `64Mi`.
2. A **Service** named **`hello`** (type `ClusterIP`) that sends port **80** to port 8080 of those
   pods.

Then delete one of the pods and watch what happens.

Keep only the files of this task in `~/k8s/`: the check compares that folder with the cluster.

## Done when
- The Deployment `hello` has 3 ready pods with the right image, label, requests and limit.
- The Service `hello` sends port 80 to all three pods.
- Another pod in the cluster gets answers from `http://hello/`, from more than one `hello` pod.
- After the check deletes one `hello` pod, three are ready again within a minute.
- The files in `~/k8s/` match what runs in the cluster (`kubectl diff -f ~/k8s/` shows nothing).

## Commands you'll use
`kubectl create deployment … --dry-run=client -o yaml`, `nano`, `kubectl apply -f`,
`kubectl get deployments,pods,services`, `kubectl get pods -w`, `kubectl delete pod`,
`kubectl describe`, `kubectl diff -f`.
