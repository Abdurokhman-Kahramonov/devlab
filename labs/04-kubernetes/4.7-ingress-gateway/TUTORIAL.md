A Service of the type `ClusterIP` only has an address inside the cluster. For visitors from outside,
a cluster has a **front door**: one web server that receives every request and sends it to the right
app by its host name and path, as nginx did in lab 2.4. In this lesson you open that door in two
ways. The practice uses the apps `demo-red` and `demo-blue` from `~/practice/`, so the real task
stays untouched.

Press **Run it** to try each command in the terminal on the right.

## The front door: Traefik

In this cluster the web server is **Traefik**. It runs as a pod like everything else:

```run
kubectl get deployment,service traefik -n kube-system
```

It is an *ingress controller*: it reads rules from the Kubernetes API and follows them at once. You
never edit Traefik's configuration. There are no rules yet, so it knows no host and answers `404`:

```run
curl -i http://127.0.0.1/
```

```run
kubectl apply -f ~/practice/demo.yaml && kubectl rollout status deployment/demo-red && kubectl rollout status deployment/demo-blue
```

```quiz
What does an ingress controller do?
- [x] It receives the requests from outside and sends them to the right Service
- [ ] It creates the pods of an app
- [ ] It gives each pod a public address
```

## Way 1: an Ingress

An **Ingress** is a list of rules: host and path → Service. `kubectl` can write one:

```run
kubectl create ingress demo-red --class=traefik --rule='red.lab.internal/*=demo-red:80' --dry-run=client -o yaml
```

`--class` says which controller should follow it; a cluster may have several. `/*` means every
path. Now for real:

```run
kubectl create ingress demo-red --class=traefik --rule='red.lab.internal/*=demo-red:80'
```

The name `red.lab.internal` is in no DNS, so give the host name to curl by hand:

```run
sleep 2; curl -H 'Host: red.lab.internal' http://127.0.0.1/
```

```run
kubectl describe ingress demo-red
```

```quiz
Two apps should be reachable at `a.example.com` and `b.example.com`, both on port 80. What do you need?
- [x] Two rules with different hosts; both use the same front door
- [ ] Two ingress controllers
- [ ] Two ports
```

## Way 2: the Gateway API

An Ingress can't do much more than host and path. Its successor, the **Gateway API**, can, and it
splits the job between two roles:

| Thing | Who cares for it | What it says |
|---|---|---|
| `Gateway` | The people who run the cluster | On which port do we listen, and who may use it? |
| `HTTPRoute` | The people who run an app | Which requests go to my Service? |

The Gateway is already there:

```run
kubectl get gateways -A
```

A route names the Gateway it belongs to (`parentRefs`), its hosts and its rules:

```run
cat ~/practice/demo-route.yaml
```

```run
kubectl apply -f ~/practice/demo-route.yaml
```

```run
sleep 2; for i in 1 2 3 4 5 6; do curl -s -H 'Host: demo.lab.internal' http://127.0.0.1/; done
```

Both versions answer, because the rule has two backends with the same **weight**. With weights, a
new version can be tried on a few customers first. This is called a **canary release**.

```quiz
The weights of two backends are 95 and 5. What happens?
- [x] About 1 of 20 requests goes to the second one
- [ ] The second one only gets requests when the first one is down
- [ ] The second one gets 5 requests and then no more
```

## Choose by header

A rule can also look at the request itself. With `matches`, only some requests follow it; a rule
without `matches` takes the rest. When several rules fit, the more precise one wins.

```run
kubectl explain httproute.spec.rules.matches.headers
```

Testers can then send a header and always see the new version, while customers don't notice.

## When it doesn't work

A route that isn't accepted is simply ignored. Its status says why:

```run
kubectl get httproute demo -o jsonpath='{range .status.parents[0].conditions[*]}{.type}={.status} {.reason}{"\n"}{end}'
```

`Accepted` is about the Gateway (name, namespace, host), `ResolvedRefs` about the Services (name,
port). Get into the habit of looking here first.

```quiz
An HTTPRoute shows `ResolvedRefs=False`. What do you check?
- [x] The names and ports of the Services in its rules
- [ ] The DNS entry of the host name
- [ ] The name of the Gateway
```

## Clean up

```run
kubectl delete -f ~/practice/demo-route.yaml -f ~/practice/demo.yaml
```

```run
kubectl delete ingress demo-red
```

Now switch to **Practice**: one Ingress for the shop, one HTTPRoute for both versions of `hello`.
