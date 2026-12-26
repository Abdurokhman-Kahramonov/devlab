# Wake me up

The shop is live, and its doors are closed. Last night it answered every fourth customer with an error, for two hours.
Nobody knew. Sam had started Prometheus and Alertmanager in the cluster last week, "so that we have monitoring". They run, and
they are green. But Prometheus watches nothing, Alertmanager tells nobody, and since your walls of lab 9.3 they couldn't
even if they wanted to.

Tonight the pager is with you. Make sure that it rings when it has to, and only then.

| | |
|---|---|
| Web page | `http://<address of the VM cap>:3000`, user `learner`, password `learner-devlab` |
| Everything of this lab | `acme/infra`, your clone is `~/infra`. As before: change, `tofu plan`, `tofu apply`, push. In `acme/shop` you change nothing |
| Prometheus | In `monitoring.tf`: Deployment and Service `prometheus`, port 9090, label `app: prometheus`. Its files are `monitoring/prometheus.yml` and `monitoring/rules.yml` |
| Alertmanager | Also there: Deployment and Service `alertmanager`, port 9093, label `app: alertmanager`. Its file is `monitoring/alertmanager.yml` |
| The shop | Pods with the label `app: shop` in the namespace `shop`. Their numbers are at port 8080, `/actuator/prometheus` |
| The **pager** (your phone) | `http://172.28.0.1:9095/page` rings, `http://172.28.0.1:9095/ticket` only writes a ticket. It runs on the VM, not in the cluster, and writes every message into `/var/lib/pager/messages` |

Please keep the names of the Deployments, the Services and their ports in the namespace `monitoring`. Everything else is up to you: the names
of alerts, labels and policies, one file or many, how Prometheus finds the shop's pods.

When a file in `monitoring/` has changed, `tofu apply` starts the pod anew, so it reads it. If the file has a mistake, the pod never gets
ready, and `tofu apply` gives up after 90 seconds: then read `kubectl -n monitoring logs deployment/prometheus`.

## Your task
1. **Watch every pod.** Prometheus asks each pod of the shop for its numbers, also pods that don't exist yet today.
2. **Two alerts** that ring the pager. Each one has to be true for **15 seconds** first:

   | When | |
   |---|---|
   | The shop is gone | no pod of the shop answers any more, for whatever reason, also when there is **no pod at all** |
   | Too many errors | **more than 5 %** of the shop's answers in the last **30 seconds** are errors (5xx) |

3. **Tell the pager**, with short times so that you can watch: 5 seconds before the first message (`group_wait`), 10 seconds before
   news about the same group (`group_interval`). When the trouble is over, the pager hears that too.
4. **Open the ways** that an alert needs through your walls, and no others. These are **all** that may be new:

```
 Prometheus ---> shop, port 8080          Prometheus -----> DNS of the cluster
 Prometheus ---> Alertmanager, 9093       Alertmanager ---> the pager, 172.28.0.1 port 9095
                                          (Alertmanager ---> DNS is fine too)
```

   Only if your Prometheus asks Kubernetes itself for the pods (`kubernetes_sd_configs`), it may reach the API of Kubernetes too, and then it
   may do without the DNS. It needs a ServiceAccount of its own and a **Role** in `shop` that may `get`, `list` and `watch` pods. No ClusterRole:
   whoever breaks into Prometheus has all its rights. Hint 2 says more.

## Try it
Nobody can open `/chaos` from outside any more, and that's good. You are the administrator, and go through the API of Kubernetes:

```bash
POD=$(kubectl -n shop get pods -l app=shop -o name | head -n 1 | cut -d/ -f2)
CHAOS=/api/v1/namespaces/shop/pods/$POD:8080/proxy/chaos
kubectl create --raw "$CHAOS/errors?percent=50" -f /dev/null     # half of this pod's answers are errors
kubectl create --raw "$CHAOS/reset" -f /dev/null                 # and that ends it
while sleep 0.2; do curl -sk -o /dev/null https://shop.test/api/products; done     # customers, in another terminal
kubectl -n shop scale deployment/shop --replicas=0               # gone. Back: --replicas=2
sudo tail -f /var/lib/pager/messages
```

Prometheus has no web page for you: it has no login, and a door for the browser would be a hole in your walls. Look at it through a tunnel:
`kubectl -n monitoring port-forward service/prometheus 9090`, and in another terminal `promtool query instant http://127.0.0.1:9090 up`.

## Done when
**The numbers**
- Two pods of the shop are ready, and no chaos is left on. Every one of them is a target of Prometheus, and is `up`.
- Prometheus, Alertmanager and the pager run, and Prometheus knows an Alertmanager.

**Tried with made-up numbers**
- The shop is away for 10 seconds: nobody is woken. All is well: nobody is woken either.
- 3 % of the answers are errors, at a very busy hour and with many "not found" (404): nobody is woken. 8 % are errors, at a quiet hour with few
  answers: somebody is.

**For real**
- The check makes errors in one pod: the pager rings within 90 seconds. The errors end: within 90 seconds the pager hears "resolved".
- The check takes all pods of the shop away: the pager rings within 90 seconds. They come back, and the new pods are targets too.

**The walls**
- The walls of lab 9.3 still stand: nobody new reaches the shop or the database, and the shop gets nowhere new.
- Prometheus and Alertmanager get to where the drawing says, and nowhere else: not to the internet, not to Gitea, not to the database.
  Nobody else gets to them, also not from inside `monitoring`.
- In Kubernetes, they may do no more than they need: no secrets, no new pods, no pods of other namespaces.

**The code**
- `tofu plan` in a fresh clone of `main` changes nothing, and every NetworkPolicy in `shop` and `monitoring` is in the code.

(The check takes **about three minutes**, and the shop is really gone for about one of them. Push before you click Check, end your own
experiments, and run no `tofu` and no push while it works. If it is stopped in the middle, the errors and the missing pods end by themselves
after a few minutes. Only when the VM was restarted meanwhile, the pods stay away: click Check again, and it puts everything back first.)

## Commands you'll use
`promtool check rules`, `promtool check config`, `promtool test rules`, `promtool query instant`, `amtool check-config`, `tofu plan`, `tofu apply`,
`kubectl -n monitoring logs`, `kubectl -n monitoring port-forward`, `git push`.

## Good to know
- **15 seconds are for the lab.** In real life, take minutes: `for: 5m`, `group_wait: 30s`. A pager that rings for every hiccup is soon in a drawer.
- **The alarm lives in the same house.** If the whole cluster is down, Prometheus is down too, and the pager stays silent. A real
  company has something outside that rings when it does **not** hear from Prometheus for a while (a "dead man's switch").
- **Prometheus forgets everything** when its pod is replaced: it has no volume here. For alerts about the last 30 seconds that's fine.
- **The pager and Alertmanager ask nobody for a password** here. Who reaches them can wake you, or silence an alert. Your walls are the
  only protection.
- What comes to your pager is text that other programs have written. Read it, and don't run it.
