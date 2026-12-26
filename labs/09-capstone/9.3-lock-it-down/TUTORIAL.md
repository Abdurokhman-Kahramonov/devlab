In lab 8.1 you closed the doors between two machines. In a cluster there are doors between pods, and at first, all of them are
open. In this lesson you close them, open one way after the other, and then make a certificate that proves who is behind
the front door. You practise with a small office in a namespace of its own, so the real task stays untouched.

**Attack only your own lab machines.** All tests here go from one of your pods to another one of your pods.

Press **Run it** to try each command in the terminal.

## No policy means: everything is allowed

In the office there is a kitchen with tea, and a desk:

```run
cd ~/practice && kubectl apply -f office.yaml && kubectl -n office rollout status deployment/kitchen --timeout=60s && kubectl -n office rollout status deployment/desk --timeout=60s && sleep 3
```

The desk asks for tea:

```run
kubectl -n office exec deploy/desk -- wget -qO- -T 3 http://kitchen
```

And somebody from the street? A **throwaway pod** is the best tool for such a question: it lives for one command, and
`--rm` deletes it afterwards. This one is in another namespace, `default`:

```run
kubectl run street --rm -i --restart=Never --quiet --image=alpine:3.25 -- sh -c 'sleep 1; wget -qO- -T 3 http://kitchen.office'
```

(The `sleep 1` gives `kubectl` the time to connect to the new pod, so that you see its answer once.)

Tea for everybody. A namespace puts things in order, but it is **no wall**. As long as there is no NetworkPolicy, each pod reaches
every other pod.

```quiz
The database is in the namespace `shop`, a test program in the namespace `play`. There are no policies. Can the test program reach the database?
- [x] Yes
- [ ] No, it is another namespace
- [ ] Only with the password
> The password protects the data, not the door. And whoever is at the door can try passwords.
```

## Close everything

This policy is the usual beginning. It is called **default deny**:

```run
cat closed.yaml
```

`podSelector: {}` chooses every pod of the namespace. `Ingress` is what comes in, `Egress` is what goes out. For a chosen pod,
only what a policy allows is allowed, and here nothing is.

```run
kubectl apply -f closed.yaml && sleep 8
```

(The network needs some seconds to learn a new rule.) From the street:

```run
kubectl run street --rm -i --restart=Never --quiet --image=alpine:3.25 -- wget -qO- -T 3 http://kitchen.office || echo "no tea"
```

Good. And from the desk?

```run
kubectl -n office exec deploy/desk -- wget -qO- -T 3 http://kitchen || echo "no tea"
```

No tea either, but look at the message: `bad address`. The desk has not even found out **where** the kitchen is.

## The first thing that breaks: names

A program knows the name `kitchen`, and asks the DNS of the cluster for the address. That is a question over the network
too, and now it is forbidden. So the first way is almost always this one:

```run
cat way-dns.yaml
```

```run
kubectl apply -f way-dns.yaml && sleep 8; kubectl -n office exec deploy/desk -- wget -qO- -T 3 http://kitchen || echo "no tea"
```

Another message: `Connection refused`. The name is known now, but the way is closed. So messages tell you where to look:

| Message | It means |
|---|---|
| `bad address`, `Name or service not known` | The program can't ask the DNS, or the name is wrong |
| `Connection refused` | A wall that says no at once, as in this cluster. Or no program listens on this port |
| `timed out` | Nobody answers. Many other walls look like this |

Look once more at the part behind `to:`. There is **one** dash, before `namespaceSelector`, and `podSelector` belongs
to it: the DNS pods **in** `kube-system`. With a dash before each of them, it is a list of two: every pod in
`kube-system`, **or** any pod with this label here. One character, and another wall.

```quiz
In a policy, `from:` has the only entry `- podSelector: {}`. Who may come in?
- [ ] Nobody
- [x] Every pod of the same namespace
- [ ] Every pod of the cluster
> An empty selector means "all", not "none". Without a namespaceSelector, it is about the own namespace.
```

## One way, two doors

```run
cat way-tea.yaml
```

Two policies for one way: the desk may go **out** to the kitchen, and the kitchen lets the desk **in**. If one of them is missing, the
way is closed. The answer needs no rule: it may always come back on the same way.

```run
kubectl apply -f way-tea.yaml && sleep 8; kubectl -n office exec deploy/desk -- wget -qO- -T 3 http://kitchen
```

Policies are **added up**. There is no "forbid" and no order: what one policy allows is allowed. So `closed` can stay, and each way is a small
policy beside it.

The port is 8080, although the desk asks the Service on port 80. The Service sends the question on, and the
policy sees only the pod and its port.

Is the street still outside?

```run
kubectl run street --rm -i --restart=Never --quiet --image=alpine:3.25 -- wget -qO- -T 3 http://kitchen.office || echo "no tea"
```

Always test both: what has to work, **and** what must not. A wall that nobody has tried is only a file.

```quiz
You want to know whether your wall works. A pod in `default` gets no answer from the shop. What else do you need to know?
- [ ] Nothing, it works
- [x] That the shop answers somebody who may ask, at the same moment
- [ ] How many policies there are
> A shop that is down gives no answer either. "Closed" counts only when somebody else gets in.
```

## What a certificate promises

Now the front door. HTTPS does two things: nobody on the way can read along, and you know **whom** you are talking to. The
second one needs a certificate. In it stands: "this key belongs to this name", and somebody has signed it. If you trust the one
who signed, you believe the sentence.

Whoever signs is a **CA**. Your browser knows about a hundred of them, and yours will **not** be one more. Never import the certificate of
a practice CA into a browser or a computer: it would then believe everything that is signed with a key that lies around on a practice
machine, also "this is your bank". You will name the CA for one command at a time.

It takes three commands. First the CA itself, a key and a certificate that it signs for itself:

```run
mkdir -p ca && cd ca && umask 077 && openssl req -x509 -newkey ec -pkeyopt ec_paramgen_curve:P-256 -noenc -days 90 -addext 'nameConstraints=critical,permitted;DNS:test' -keyout ca.key -out ca.crt -subj "/CN=Office CA"; ls -l
```

`umask 077` means: only you may read the new files. `nameConstraints` is a second lock: this CA counts only for names that end in
`.test`. Second, a key for the server, and a **request** (CSR): "please sign that this key
belongs to office.test":

```run
openssl req -newkey ec -pkeyopt ec_paramgen_curve:P-256 -noenc -keyout office.key -out office.csr -subj "/CN=office.test"
```

Third, the CA signs:

```run
openssl x509 -req -in office.csr -CA ca.crt -CAkey ca.key -CAcreateserial -days 10 -extfile <(printf 'subjectAltName=DNS:office.test') -out office.crt
```

What stands in it? Nothing secret, everybody may see a certificate:

```run
openssl x509 -in office.crt -noout -subject -issuer -dates -ext subjectAltName
```

Browsers look for the name only in **subjectAltName**. Some tools, `curl` for example, still accept a certificate that has the name only in
`CN`. So a missing line may go unnoticed until the first customer comes.

Now somebody checks it. First without knowing your CA, then with it:

```run
openssl verify office.crt; echo; openssl verify -CAfile ca.crt office.crt
```

The certificate is the same both times. Trust is on the side of the one who asks.

```quiz
Which file may never get into somebody else's hands, because with it they could make a certificate for any name that you would believe?
- [ ] office.crt
- [ ] ca.crt
- [x] ca.key
> `ca.crt` you give to everybody who shall trust you. `office.key` would be bad too, but only for one name.
```

## HTTPS at the front door

Traefik takes the certificate from a Secret of the type `tls`:

```run
kubectl -n office create secret tls office-tls --cert=office.crt --key=office.key && cd .. && umask 022
```

```run
cat door.yaml
```

A new way for Traefik (it is a pod too, so it needs one), and an Ingress with a part `tls`: for this name, take
the certificate from this Secret.

```run
kubectl apply -f door.yaml && sleep 8; curl --cacert ca/ca.crt --resolve office.test:443:127.0.0.1 https://office.test/menu
```

`--cacert` says whom to trust, and `--resolve` where `office.test` is, because no DNS knows it. If the Secret were missing or had another name, Traefik
would show an emergency certificate of its own, `TRAEFIK DEFAULT CERT`, and `curl` would refuse it. Please don't get used to `curl -k`: it means "I believe
everybody".

Is plain HTTP closed now?

```run
curl --resolve office.test:80:127.0.0.1 http://office.test/menu
```

No! `tls` has opened a second entrance, and the first one is still there. For Traefik, the entrances are called `web` (port 80) and
`websecure` (port 443). An **annotation** at the Ingress, a note for the one who reads it, says which of them counts:

```run
kubectl -n office annotate ingress kitchen traefik.ingress.kubernetes.io/router.entrypoints=websecure && sleep 3; curl -s -o /dev/null -w '%{http_code}\n' --resolve office.test:80:127.0.0.1 http://office.test/menu
```

```quiz
You want customers to see only the page `/`, and no other one. Which path is right?
- [ ] `/` with `pathType: Prefix`
- [x] `/` with `pathType: Exact`
- [ ] No path at all
> Every path begins with `/`. So as a Prefix, it means "all pages".
```

## Clean up

```run
kubectl delete namespace office; rm -rf ~/practice/ca; cd ~
```

Now switch to **Practice**: the shop has customers, and too many open doors.
