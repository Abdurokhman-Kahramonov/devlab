# Scale with the load

On Friday Acme Tea Co. starts its yearly sale. Last year the shop broke down within minutes; the
rest of the year one pod is plenty. Nobody wants to sit there adding pods by hand, so the cluster
shall do it: a **HorizontalPodAutoscaler** (HPA) measures how busy the pods are and changes their
number.

The shop runs with one pod from `~/k8s/shop.yaml`. A load test is ready too: `~/k8s/load/load.yaml`
is a **Job** that plays 20 impatient customers for two minutes, with the tool **k6**.

## Your task
1. In `~/k8s/shop.yaml`, give the shop's container a CPU **request** of `250m` and a CPU **limit**
   of `1`. An HPA compares the CPU a pod uses with its request; without one it can't work.
2. In the same file, remove the line `replicas: 1` from the Deployment: from now on the HPA decides
   the number. Apply the file.
3. Create an HPA named **`shop`** (`autoscaling/v2`) for the Deployment `shop`:
   - between **1** and **4** pods;
   - target: **60 %** CPU **utilization**;
   - when the load is gone, it waits **30 seconds** before it removes pods (normally 5 minutes):
     `stabilizationWindowSeconds` of `scaleDown`.
4. Start the load test with `kubectl apply -f ~/k8s/load/` and watch the HPA at work.

## Done when
- The shop's container has the CPU request and limit, and the shop is ready.
- The HPA `shop` has the right target, limits and waiting time, and shows a CPU value (not
  `<unknown>`).
- Without load, the shop runs with 1 pod.
- Under the check's own load test, the HPA starts more pods and a second one becomes ready.

The check needs two to five minutes. If your own load test has just run, it first waits until the
shop is back at one pod.

## Commands you'll use
`nano`, `kubectl apply -f`, `kubectl autoscale … --dry-run=client -o yaml`, `kubectl get hpa -w`,
`kubectl describe hpa`, `kubectl top pods`, `kubectl get jobs`, `kubectl logs job/load`,
`kubectl delete job load`.
