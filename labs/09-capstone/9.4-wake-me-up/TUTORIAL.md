In lab 7.6 one Prometheus watched one shop at one address. In a cluster, pods come and go, and each new one has a new address. In this
lesson you see how to find them all, why an alarm can stay silent just when **everything** is gone, and where a message can
get stuck on its way to you. You practise with a small bakery, so the real task stays untouched.

Press **Run it** to try each command in the terminal.

## One name, one address

The bakery has two ovens, and two Services for them:

```run
cd ~/practice && kubectl apply -f bakery.yaml && kubectl -n bakery rollout status deployment/oven --timeout=60s; kubectl -n bakery get pods,services -o wide
```

Look at the addresses of the pods, in the column `IP`. Now ask the DNS of the cluster for the Service `oven`:

```run
kubectl -n bakery exec deploy/oven -- nslookup -type=a oven.bakery.svc.cluster.local
```

One address, and it belongs to no pod. It is the counter of the bakery: behind it, one of the ovens gets your order, each time perhaps
another one. For customers that's perfect. For a doctor who wants to look at **every** oven, it's useless: he
would measure one of the two, and never know which.

The second Service has `clusterIP: None`. That is called **headless**: it has no address of its own.

```run
kubectl -n bakery exec deploy/oven -- nslookup -type=a oven-pods.bakery.svc.cluster.local
```

Two addresses, the ones of the pods. And when there are more?

```run
kubectl -n bakery scale deployment/oven --replicas=3 && kubectl -n bakery rollout status deployment/oven --timeout=60s; sleep 6; kubectl -n bakery exec deploy/oven -- nslookup -type=a oven-pods.bakery.svc.cluster.local
```

Three. Nobody had to write anything down. Prometheus can ask such a name again and again (`dns_sd_configs`), or it asks
Kubernetes itself for the pods (`kubernetes_sd_configs`; for that it needs a Role that may read the pods of this one namespace, and
no more). Both are called **service
discovery**.

```quiz
Prometheus has the Service `oven` as its only target. One of the two ovens is broken. What does Prometheus see?
- [ ] The broken oven
- [x] Sometimes a good oven, sometimes a broken one, under the same name
- [ ] Two targets, one of them down
> And the counters of two pods in one line jump up and down. No rate of them means anything.
```

## Nothing is not zero

`up` is the number that Prometheus writes for each target: 1, it answered; 0, it didn't. So this looks like a good alarm
for "the ovens are gone":

```run
cat oven-gone.yml
```

There are two rules, and they seem to say the same. Let us play it with made-up numbers: a minute with two ovens, and then both pods are gone. With
the pod, its target disappears too, and so does its line in Prometheus. `stale` means exactly that:

```run
cat oven-gone-test.yml
```

The test expects that both alerts fire 20 seconds later.

```run
promtool test rules oven-gone-test.yml
```

`FAILED`, for one of them: `OvenIsZero`, `got: nil`. Nothing! The rule asks "which `up` is 0?". But there is no `up` any more, so there is
nothing to compare. This alarm rings when an oven is broken, and stays silent when all of them are gone.

`absent(...)` turns it around: it gives a 1 when the question in the brackets has **no** answer. "Is there no oven with a 1?" is true in both
cases, broken or gone.

```quiz
You alert on `queue_length > 100`. The program that counts the queue crashes. What happens?
- [ ] The alert fires
- [x] Nothing, the number is gone
- [ ] The number becomes 0
> A missing number is never larger than 100. Every alert needs a second one that says "I can't see any more".
```

## A share, not a number

How much burnt bread is too much? Two rules again:

```run
cat bread.yml
```

The first counts burnt loaves, the second one asks for their share. The test plays a busy Saturday, when 1 of 100 loaves is burnt, and a
quiet Monday, when it's every second one:

```run
cat bread-test.yml; promtool test rules bread-test.yml
```

`SUCCESS`, but look at what was expected. On Saturday the **count** rings, although all is well. On Monday, when half
of the bread is burnt, it stays silent. The share is right both times.

```quiz
At night the shop has two customers in a minute. One of them gets an error. What does an alert on "more than 5 % of the answers in the last 30 seconds" do?
- [x] It may ring: one of few is a large share
- [ ] Nothing, one error is nothing
- [ ] It counts until morning
> True, and that is the price. `for` helps: a single error is soon out of the 30 seconds. Some companies also ask for a smallest number of requests.
```

## The way of an alert

An alert takes several steps until it rings. With walls around the namespaces, each step needs a door:

| Step | From | To | Is it stuck here? |
|---|---|---|---|
| 1 | Prometheus | the DNS | The target isn't there: `no such host`, or no answer in the log |
| 2 | Prometheus | the pod | The target is there, but `down`. The reason is in `lastError` |
| 3 | Prometheus decides | | The alert is missing, or it is `pending` |
| 4 | Prometheus | Alertmanager | It is `firing`, but Alertmanager doesn't know it |
| 5 | Alertmanager | the pager | Alertmanager's log says `Notify for alerts failed` |

So don't change things at random. Ask at each step, from the left to the right, and repair the first one that has stopped. For the cluster's own
answer about step 2, a tunnel is enough. `port-forward` goes through the node, and the node may pass every wall:

~~~bash
kubectl -n monitoring port-forward service/prometheus 9090
curl -s http://127.0.0.1:9090/api/v1/targets | jq '.data.activeTargets[] | {scrapeUrl, health, lastError}'
~~~

Step 5 has a small trap. A pager outside the cluster is no pod, so no label can name it. Its door needs an **address**: `ipBlock`
with `/32`, which means exactly this one. If something else lives at the same address, only the **port** tells them apart.

```quiz
Prometheus says that the alert is firing. The pager is silent. Where do you look first?
- [ ] At the shop
- [ ] At the rule
- [x] At Alertmanager: did it get the alert, and what does its log say?
> The first three steps have worked. The mistake is behind them.
```

## Who watches the watchman?

Nobody hears a broken alarm. A shop that is down makes noise: customers call. When a policy cuts Prometheus off, everything looks fine: no
error, no page, a quiet night. It is quiet either way.

Two habits help. **Test the alarm for real**, as with a fire alarm: break something on purpose, and wait until it rings. And let one alert
fire **always**. Something outside, in another house, expects it every few minutes, and rings when it does *not* come. This is called a
**dead man's switch**.

```quiz
Your pager hasn't rung for three weeks. What do you know?
- [ ] Everything is fine
- [ ] The alarm is broken
- [x] One of the two
```

## Clean up

```run
kubectl delete namespace bakery; cd ~
```

Now switch to **Practice**: the shop needs a pager that rings.
