`Running` only says that a process exists. It may still be starting, or be stuck. **Probes** are
small questions that Kubernetes asks each container, every few seconds, to find out how it really
is. In this lesson you make probes fail on purpose and watch what happens. The practice uses the
app `demo` from `~/practice/demo.yaml`, so the real task stays untouched.

Press **Run it** to try each command in the terminal on the right.

## Three questions

| Probe | Question | When the answer is no |
|---|---|---|
| `startupProbe` | Has it started yet? | Kubernetes waits, and restarts it when the time is up |
| `readinessProbe` | Can it take requests now? | It gets no traffic, but keeps running |
| `livenessProbe` | Does it still work at all? | Its container is restarted |

Most probes are web requests: a status from 200 to 399 means yes; anything else, or no answer in
time, means no. The practice app is nginx with two empty files, one for each probe:

```run
cat ~/practice/demo.yaml
```

```run
kubectl apply -f ~/practice/demo.yaml && kubectl rollout status deployment/demo
```

```quiz
A pod is busy and can't take more requests for a minute, but it isn't broken. Which probe should say no?
- [x] Readiness: no traffic for now, and no restart
- [ ] Liveness: restart it
- [ ] Startup
```

## Not ready: no traffic

The Service sends requests to the pods listed here:

```run
kubectl get endpointslices -l kubernetes.io/service-name=demo
```

There are two addresses. Now take away the file `ready` in **one** pod. The first line stores the
name of a pod in a variable:

```run
POD=$(kubectl get pods -l app=demo -o name | head -n 1); echo $POD
```

```run
kubectl exec $POD -- rm /usr/share/nginx/html/ready
```

The probe asks every 2 seconds and needs 2 failures in a row. Wait for it, then look:

```run
kubectl wait --for=condition=Ready=false $POD --timeout=30s && kubectl get pods -l app=demo
```

One pod is `0/1`, with `RESTARTS` still 0: it keeps running, and customers only reach the other
one. Put the file back, and it is in again:

```run
kubectl exec $POD -- touch /usr/share/nginx/html/ready
```

```run
kubectl wait --for=condition=Ready $POD --timeout=30s
```

```quiz
What does Kubernetes do with a pod whose readiness probe fails?
- [x] It stops sending requests to it and keeps asking
- [ ] It deletes the pod
- [ ] It restarts the container
```

## Not alive: restart

Now the other file:

```run
kubectl exec $POD -- rm /usr/share/nginx/html/alive
```

The liveness probe asks every 5 seconds and gives up after 2 failures, so wait a moment:

```run
sleep 15; kubectl get pods -l app=demo
```

`RESTARTS` went up by one. It is the same pod with a **new container**, made from the image, so the
file is there again and the probe is happy. The Events tell the story:

```run
kubectl describe $POD | tail -n 8
```

```quiz
After a liveness failure, what is new?
- [x] The container; the pod keeps its name and address
- [ ] The pod, with a new name
- [ ] The node
```

## Choose the numbers

| Field | Meaning | Default |
|---|---|---|
| `periodSeconds` | How often it asks | 10 |
| `failureThreshold` | How many failures in a row mean "no" | 3 |
| `timeoutSeconds` | How long it waits for an answer | 1 |

`periodSeconds` × `failureThreshold` is how long a problem may last before something happens. A
slow starter gets a **startup probe** with a large product. The other two probes wait until it has
succeeded once, so they can stay strict.

```run
kubectl explain deployment.spec.template.spec.containers.startupProbe.failureThreshold
```

```quiz
An app needs up to a minute to start. How do you keep the liveness probe from killing it too early?
- [x] With a startup probe that allows more than a minute
- [ ] With `replicas: 2`
- [ ] With a liveness probe that asks every 10 minutes
> A very slow liveness probe would also be slow when the app really hangs.
```

## Choose the question

A liveness probe should only ask about the **process itself**. Imagine it also checked the
database: the database is away for a minute, the probe fails in **every** pod, and Kubernetes
restarts them all. Nothing is repaired, and now the whole app is starting up too. "I can't reach my
database" is a matter for readiness.

```quiz
Which question is right for a liveness probe?
- [x] Does this process still answer?
- [ ] Does the database answer?
- [ ] Do all other services answer?
```

## Clean up

```run
kubectl delete -f ~/practice/demo.yaml
```

Now switch to **Practice** and give the shop its three probes.
