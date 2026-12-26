# Lock it down

The shop is live, and Nodira had a look at it before the first customer does. After ten minutes she put a note on
your desk: every pod in the cluster can talk to the database. The shop could send all orders to any address on the
internet. Passwords would travel over plain HTTP. And `http://shop.test/chaos`, a page for our own tests, is
open for everybody.

Close all doors, and open only those that the shop needs.

> **Attack only your own lab machines.** In this lab you test your walls from inside: does this pod get an answer
> from that one? Do that only on this VM. Asking other people's machines for open doors is not allowed without their
> permission, and in many countries it is a crime.

| | |
|---|---|
| Web page | `http://<address of the VM cap>:3000`, user `learner`, password `learner-devlab` |
| The platform | `acme/infra`, your clone is `~/infra`. As in lab 9.1: change, `tofu plan`, `tofu apply`, push |
| The shop | `acme/shop`, your clone is `~/shop`. As in lab 9.2: the pipeline brings every push to the cluster |
| Pages of the shop | `/`, `/api/products` and `/api/orders` for customers; `/actuator/…` (health and numbers for us) and `/chaos` (makes errors, for tests) |
| Pods | The shop: label `app: shop`, port 8080. The database: label `app: postgres`, port 5432 |
| Traefik, the front door | In the namespace `kube-system`, label `app.kubernetes.io/name: traefik` |
| DNS of the cluster | In `kube-system`, label `k8s-app: kube-dns`, port 53, UDP and TCP |
| Keys | `~/secrets/pipeline.key` opens the encrypted files in `k8s/`. Your `.sops.yaml` of lab 9.2 is there |

These are **all** ways that may be open:

```
 customer --https--> Traefik ----> shop ----> postgres
                                     |
                                     +------> DNS of the cluster

 monitoring:  nobody in, nobody out  (lab 9.4 opens what it needs)
```

A **NetworkPolicy** is a rule of Kubernetes that says who may talk to a pod, and to whom the pod may talk. A **CA**
(certificate authority) signs certificates: whoever trusts the CA trusts what it has signed. You will be your own one.

## Your task
1. **Walls, in code.** Write NetworkPolicies in `acme/infra`: first nobody may talk in `shop` and `monitoring`, in
   both directions, then only the ways of the drawing.
2. **A CA of your own**, in `~/ca`: the key `ca.key` and the certificate `ca.crt`. The key never leaves this folder. It gets
   into no repository, not even encrypted.
3. **HTTPS for `shop.test`**, with a server certificate that your CA has signed. It goes into the cluster as the Secret
   `shop-tls`, and into `acme/shop` as `k8s/tls.yaml`, encrypted with SOPS like the password in lab 9.2. Your pipeline
   brings it.
4. **Only what customers need.** From outside there is only the page `/` itself and everything under `/api`, only over
   HTTPS, and only for the name `shop.test`.

Fixed are only the names above: `~/ca/ca.key`, `~/ca/ca.crt`, `shop-tls` and `k8s/tls.yaml`. One policy or ten, their
names, the kind of key, Ingress or a route of Traefik: you decide.

## Done when
**The shop**
- The newest run on `main` of `acme/shop` is green, and two pods of the shop run its image.

**Walls**
- Only Traefik reaches the shop, and only the shop reaches the database. Also no other pod in the namespace `shop` does.
- The shop gets only to its database and to the cluster's DNS: not to the internet, not to Gitea, not to the API of
  Kubernetes. The database and any other pod in `shop` get nowhere (DNS is fine).
- Nobody gets into `monitoring`, and its pods get nowhere (DNS is fine).
- A new pod of the shop gets ready behind the walls.

**HTTPS**
- `https://shop.test/api/products` answers for somebody who trusts only `~/ca/ca.crt`. The certificate has this name
  in its `subjectAltName` (browsers look only there), is good for at least 30 more days, and is not the certificate of the
  CA itself. The one of the CA is good for at least 30 more days, too.
- The server has a key of its own, not the one of the CA.
- `~/ca/ca.key` belongs to `~/ca/ca.crt`, and only you can read it.
- The certificate that the server shows is the one in `k8s/tls.yaml`. The file is encrypted, and the pipeline's key and
  Nodira's key both open it.

**From outside**
- Over plain HTTP, the shop gives out nothing. "Not found" is fine, and so is a redirect to HTTPS.
- `/actuator`, `/chaos` and all other pages are closed from outside, also in disguise (`//chaos`, `/api/../chaos`).
  Under another name than `shop.test`, nothing answers: the check also asks for every name in your routes. So write your
  routes in a form that it can read: an Ingress, or `Host` with `Path` or `PathPrefix`, without patterns.
- No route opens Traefik's own pages (services that end in `@internal`), no Middleware uses `forwardAuth`, and there is no
  route for plain TCP or UDP (`IngressRouteTCP`, `IngressRouteUDP`).

**The code**
- All walls are in the code: `tofu plan` in a fresh clone of `main` changes nothing, and when somebody deletes all
  NetworkPolicies in `shop` and `monitoring`, `tofu apply` brings them back.
- No private key, also no age key, is in a commit of the two repositories or in a log of the pipeline, also not in base64.

(The check takes **about half a minute**, and up to two minutes or more when something is wrong. It starts small pods of its own, deletes one pod of the shop, and once deletes
all NetworkPolicies in the two namespaces for some seconds. It puts everything back; if it is stopped in the middle, the
policies come back by themselves after three minutes. Only when the VM restarts in just that moment, they come back with the
next Check, or with your `tofu apply`. Push before you click Check, and run no
`tofu` and no push while it works.)

## Commands you'll use
`tofu plan`, `tofu apply`, `kubectl -n shop get networkpolicies`, `kubectl run … --rm -i`, `kubectl exec`,
`openssl req`, `openssl x509`, `openssl verify`, `kubectl create secret tls … --dry-run=client -o yaml`, `sops encrypt`,
`curl --cacert`, `curl --path-as-is`, `git push`.

In OpenTofu a policy is a `kubernetes_network_policy_v1`, or your YAML in a `kubernetes_manifest`.

## Good to know: what this protects, and what not
- **Walls limit the damage, they don't prevent the break-in.** Whoever takes over the shop still gets to the database: the
  shop has to. But not to Gitea and not to the cluster. And sending the orders away gets much harder, not impossible: the DNS
  of the cluster asks other servers for names it doesn't know, and small pieces of data can hide in such names.
- **The node goes through every wall.** Kubernetes needs that for its probes. Who is root on the VM can reach each pod.
- **Traefik stands outside the walls.** It has to reach the shop, and nothing limits where it may go. So who may write
  routes can send Traefik to other places. The line about routes above is a test, not a wall: `deployer` can still make
  such a route tomorrow, and nothing stops it. And an administrator can write the addresses behind a Service by hand:
  Traefik follows them anywhere. `deployer` may not do that, and the check doesn't look for it.
- **Never import `ca.crt` into your browser or your computer.** Your computer would then trust everything this CA signs, and
  its key lies on a practice machine. Whoever gets the key could be your bank. In this lab, `curl --cacert ~/ca/ca.crt` trusts it for one
  command only. If you want to look with a browser, let it warn you.
- **The certificate convinces only those who trust your CA**: here, that one command. A real shop takes its certificate from a CA that
  browsers know already, for example Let's Encrypt, and a program renews it. This certificate ends one day, and nobody will
  remind you: write the date down.
- **`deployer` reads the key of the certificate** in the cluster, as every Secret in `shop`. The key of your CA is not
  there. With that one, somebody could make certificates for any name, and you would trust them all.

If a private key gets into a commit or a log: in real life you would make a new one. Here, click **Reset** and
start again.
