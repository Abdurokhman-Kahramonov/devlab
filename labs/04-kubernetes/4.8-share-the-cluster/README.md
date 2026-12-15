# Share the cluster, empty a node

Two teams of Acme Tea Co. use the same cluster, and everything sits in the namespace `default`.
Last week team B started a report with a typing error in its memory setting, and team A's
website had no room left. Also, the node **`k3d-devlab-agent-1`** gets a new disk today, so
it must be empty, while the website stays online.

This runs in `default` now, from the files in `~/k8s/`:
- `hello.yaml`: team A's website **`hello`**, 3 pods and a Service;
- `report.yaml`: team B's **`report`**, 1 pod. It doesn't say how much CPU or memory it needs.

## Your task
1. Create the namespaces **`team-a`** and **`team-b`**. Move `hello` (Deployment and Service) to
   `team-a` and `report` to `team-b`; nothing of them stays in `default`.
2. In `team-b`, set limits for the team as a whole, with a **ResourceQuota** named **`team-b`**:
   at most **5** pods, **500m** requested CPU (`requests.cpu`) and **512Mi** requested memory
   (`requests.memory`).
3. Also in `team-b`, a **LimitRange** named **`defaults`** for containers that don't say what they
   need: request `50m` CPU and `32Mi` memory, limit `200m` CPU and `64Mi` memory.
4. In `team-a`, a **PodDisruptionBudget** named **`hello`**: during maintenance, at most **one** pod
   of `hello` may be missing.
5. Now empty the node: **drain** `k3d-devlab-agent-1`. Leave it like that (*cordoned*), the
   technician is on the way.

## Done when
- `hello` runs with 3 ready pods in `team-a` and answers at `http://hello.team-a/`; `report` runs in
  `team-b`; both are gone from `default`.
- `team-b` has the quota, and a pod that asks for more is refused.
- A pod in `team-b` without any settings gets the defaults.
- The PodDisruptionBudget allows one disruption of `hello` at a time.
- `k3d-devlab-agent-1` takes no new pods, and only pods of DaemonSets are left on it.

## Commands you'll use
`kubectl create namespace`, `kubectl apply -n … -f …`, `kubectl delete -n … -f …`,
`kubectl create quota`, `kubectl create poddisruptionbudget`, `nano`, `kubectl describe quota -n …`,
`kubectl drain`, `kubectl get pods -A -o wide`, `kubectl get events -n …`.
