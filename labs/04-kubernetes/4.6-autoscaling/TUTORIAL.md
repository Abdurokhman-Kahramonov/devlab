How many pods does an app need? That depends on the hour. A **HorizontalPodAutoscaler** (HPA) looks
at how busy the pods are, every 15 seconds, and changes their number. In this lesson you build one
for a small web server, make it sweat and watch it grow. The practice uses the app `demo` from
`~/practice/demo.yaml`, so the real task stays untouched.

Press **Run it** to try each command in the terminal on the right.

## How busy is it?

The cluster has a **metrics server** that measures every node and pod. `kubectl top` shows it:

```run
kubectl top nodes
```

```run
kubectl top pods || echo "no numbers yet, try again in a minute"
```

The first numbers of a new pod take about a minute. CPU is counted in thousandths of a core: `5m` is half a percent of one core.

```run
kubectl apply -f ~/practice/demo.yaml && kubectl rollout status deployment/demo
```

The demo container **requests** `10m` CPU:

```run
grep -A 6 resources ~/practice/demo.yaml
```

```quiz
A container requests `200m` CPU and uses `100m` right now. What is its CPU utilization?
- [x] 50 %
- [ ] 100 %
- [ ] 10 %
> Utilization is use divided by **request**. Without a request there is nothing to compare with, and an HPA shows `<unknown>`.
```

## Create an HPA

"Keep the pods at about 50 % of what they request; at least 1 pod, at most 3":

```run
kubectl autoscale deployment demo --min=1 --max=3 --cpu=50%
```

The first numbers need up to a minute. Until then the target says `<unknown>`:

```run
kubectl wait --for=condition=ScalingActive hpa/demo --timeout=120s
```

```run
kubectl get hpa
```

The HPA's sum is simple: *pods needed = pods now × use now ÷ target*. One pod at 150 % with a target
of 50 % gives 1 × 150 ÷ 50 = 3 pods.

```quiz
2 pods run at 90 % CPU, and the target is 60 %. How many pods does the HPA want?
- [x] 3
- [ ] 2
- [ ] 4
> 2 × 90 ÷ 60 = 3.
```

## Make it work hard

A small pod asks the demo for its page as fast as it can:

```run
kubectl run noise --image=alpine:3.25 --command -- sh -c 'while :; do wget -qO /dev/null http://demo/; done'
```

```run
for i in 1 2 3 4 5 6; do sleep 12; kubectl get hpa demo --no-headers; done
```

Watch `REPLICAS` grow. `kubectl get hpa -w` would show the same live, until you press **Ctrl+C**.
Each decision is written down, too:

```run
kubectl describe hpa demo | tail -n 5
```

```quiz
Why do the new pods help?
- [x] The Service spreads the requests over more pods
- [ ] They make the first pod faster
- [ ] They give the node more CPU
```

## Make it quiet again

```run
kubectl delete pod noise --grace-period=1
```

The number does **not** drop right away. An HPA waits 5 minutes before it removes pods, in case the
load comes back. That time is a setting:

```run
kubectl explain hpa.spec.behavior.scaleDown.stabilizationWindowSeconds
```

```quiz
Why does an HPA add pods quickly, but remove them slowly?
- [x] Too few pods hurt customers at once; too many only cost a little
- [ ] Deleting a pod takes 5 minutes
- [ ] It is an error in Kubernetes
```

## What an HPA can't do

More pods only help when the work can be **shared**. A single request that keeps one CPU busy for a
minute stays in its pod, however many others there are. You can see this in the lab: the shop has an
address that burns CPU in the one pod that gets the request.

An HPA and a fixed number also don't go together. If the Deployment's file says `replicas: 1`, every
`kubectl apply` sets it back to 1 in the middle of the rush. So leave that line out.

```quiz
Your Deployment has an HPA. What do you do with `replicas` in its YAML file?
- [x] Remove the line
- [ ] Set it to the maximum
- [ ] Set it to 0
```

## Clean up

```run
kubectl delete hpa demo
```

```run
kubectl delete -f ~/practice/demo.yaml
```

Now switch to **Practice**. After the task, try this one: `kubectl exec deploy/shop -- …` has no
`curl`, so send the request from a helper pod, then watch `kubectl top pods`: only one pod gets hot.

```
kubectl run tea --rm -it --restart=Never --image=alpine:3.25 -- wget -qO- --post-data= 'http://shop/chaos/cpu?seconds=60'
```
