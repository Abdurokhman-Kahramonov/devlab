# Tell Kubernetes when your app is healthy

Acme Tea Co.'s **shop** now runs in the cluster: two pods and a Service, from `~/k8s/shop.yaml`.
Two complaints came in during the first week:

- **Every release hurts.** For a while after each rollout, customers get *connection refused*. The
  shop is a Java app that needs 10 to 30 seconds to start, but Kubernetes sends it traffic at once.
- **A frozen pod stays frozen.** Last night one shop process hung. It was still "Running", so
  nobody replaced it, and half of the customers waited forever.

Kubernetes can handle both. It only has to know how to ask the app how it is doing. The shop
(port **8080**) has an address for each question:

| Address | Answers 200 when |
|---|---|
| `/actuator/health/liveness` | the process itself works |
| `/actuator/health/readiness` | it can serve customers: started, and its database answers |
| `/actuator/health` | everything, including its database, is fine |

## Your task
Edit `~/k8s/shop.yaml`, give the container of the Deployment **`shop`** three probes, and apply it:

1. A **startup probe** that gives the shop **at least 60 seconds** to start.
2. A **readiness probe**, so that a pod only gets traffic when it can serve customers.
3. A **liveness probe**, so that a frozen process is restarted. It must not give up after a single
   failed try, but must react **within 60 seconds**.

Pick the right address for each. Think about this one: what would happen to *all* shop pods if the
liveness probe depended on the database, and the database went away for a minute?

Try it out: `sudo pkill -STOP -n java` freezes the newest shop process. Watch the pods
(`kubectl get pods -w`) for two minutes.

## Done when
- The three probes are set on the right addresses, with sensible numbers.
- Both `shop` pods are ready.
- While the check restarts all shop pods, one after the other, no request to `http://shop/` fails.
- The check freezes one shop process: its pod stops getting traffic, is restarted and gets ready
  again, without your help.

The check needs two to three minutes: it waits for real restarts.

## Commands you'll use
`nano`, `kubectl apply -f`, `kubectl explain`, `kubectl rollout status`, `kubectl get pods -w`,
`kubectl describe pod`, `kubectl get endpointslices`, `kubectl rollout restart`.
