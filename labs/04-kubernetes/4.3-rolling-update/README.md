# Roll out a new version, and back

The greeting app `hello` of Acme Tea Co. runs in version **1.0**: three pods and a Service, from
the file `~/k8s/hello.yaml`. Two new versions are waiting in the registry:

- **1.1** is tested and fine.
- **1.2** came in late on a Friday. Nobody has really tested it.

In lab 2.9 you wrote a deploy script with a health check and a rollback. Kubernetes has both built
in; you only have to set it up and use it. Customers must not notice anything.

## Your task
1. In `~/k8s/hello.yaml`, give the Deployment a rolling-update strategy that **never** runs with
   fewer than three ready pods and starts **one** extra pod at a time: `maxUnavailable: 0`,
   `maxSurge: 1`.
2. Roll out version **1.1** (`registry.localhost:5000/hello:1.1`) and wait until it is complete.
3. Roll out version **1.2** and watch. It never completes. Find out what the new pod is doing
   and check that `hello` still answers.
4. Write the **revision number** of the failed 1.2 rollout to `~/answers/rollout.txt`:
   ```
   bad-revision=<number>
   ```
5. Go back to **1.1**, and make `~/k8s/hello.yaml` say 1.1 again too.

## Done when
- The strategy has `maxUnavailable: 0` and `maxSurge: 1`.
- All three pods run 1.1, and the rollout is complete.
- The rollout history shows that 1.2 was tried; none of its pods is left.
- `~/answers/rollout.txt` has the right revision number.
- The pods still have their readiness probe on `/health`.
- `~/k8s/hello.yaml` matches the cluster (`kubectl diff -f ~/k8s/` shows nothing).
- While the check replaces all pods once more, not a single request to `hello` fails.

## Commands you'll use
`nano`, `kubectl apply -f`, `kubectl rollout status --timeout=…`, `kubectl rollout history`,
`kubectl get pods,replicasets -o wide`, `kubectl describe pod`, `kubectl logs`,
`kubectl rollout undo`, `kubectl diff -f`.
