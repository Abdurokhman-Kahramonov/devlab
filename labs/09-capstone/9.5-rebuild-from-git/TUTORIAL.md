"Everything is in Git" is easy to say. In this short lesson you lose a small bakery on purpose, and bring it back. You see what a plan looks
like when the cluster is empty, what to do with a lock whose owner is dead, and which things Git can never give back.

Press **Run it** to try each command in the terminal.

## A bakery, half in code

```run
cd ~/practice && cat bakery.tf && tofu init
```

A namespace and the recipes. The state goes to Gitea, as in lab 9.1 (`state.tf`). Build it:

```run
tofu apply -auto-approve
```

The bakery opens. Customers order, and somebody hangs up a sign with `kubectl`, "only for today":

```run
kubectl -n bakery create configmap orders --from-literal=monday="3 loaves" --from-literal=tuesday="5 loaves"; kubectl -n bakery create configmap sign --from-literal=text="Ring twice"
```

In the evening there is a backup. Only the data, and without what belongs to this one cluster (`uid`, `resourceVersion`):

```run
kubectl -n bakery get configmap orders -o json | jq '{apiVersion, kind, metadata: {name: .metadata.name, namespace: .metadata.namespace}, data}' > orders-backup.json; cat orders-backup.json
```

## The accident

```run
kubectl delete namespace bakery
```

All gone. At the same moment, Ben's laptop died in the middle of a `tofu apply`. We play that: this command locks the state in his name.

```run
curl -s -o /dev/null -w '%{http_code}\n' -K <(printf 'user = "%s:%s"\n' "$TF_HTTP_USERNAME" "$TF_HTTP_PASSWORD") -H 'Content-Type: application/json' --data @dead-lock.json http://ci:3000/api/packages/learner/terraform/state/bakery/lock
```

`200`: locked. Now look at the damage:

```run
tofu plan
```

`Error acquiring the state lock`. A **lock** makes sure that only one program writes the state. A program that ends takes its lock away. One that dies can't:
the lock is **stale**. No program can know the difference between "still working" and "dead". You can: read `Who` and `Created`, and ask Ben.

```run
tofu force-unlock -force 0b5e0c1d-7a51-4c0e-9d43-51f0ba4e2a77
```

(Without `-force`, it asks you once more. That's the better habit.)

```quiz
The lock is two minutes old, and belongs to a colleague who doesn't answer. What do you do?
- [ ] force-unlock, it is urgent
- [ ] Delete the state, then there is no lock
- [x] Find out whether the program still runs, and wait until you know
> Two programs that write at the same time leave a state that is true for neither of them.
```

## A plan against an empty cluster

```run
tofu plan
```

`2 to add`. In the state, the bakery still exists. But OpenTofu asked the cluster for each object, and got "not found". On a normal day
such a plan would be an alarm: why does it want to make everything again? Today it is the right answer.

Always compare the plan with what you know. Only `+` on an empty cluster is good. Only `+` on a cluster that is **alive** means that you look at the wrong
cluster, or at the wrong state.

```run
tofu apply -auto-approve; kubectl -n bakery get configmaps
```

The recipes are back. (`kube-root-ca.crt` is made by Kubernetes itself.) Two things are missing.

```quiz
Why is the sign not there?
- [ ] The backup was too old
- [x] It was never in the code, so nobody knows about it
- [ ] The state was locked
> It gave no error and no warning. What was made by hand is lost silently, and you notice when a customer rings only once.
```

## What Git can't give back

The orders are not in Git either, and that is right: they are **data**. Data comes from a backup.

```run
kubectl apply -f orders-backup.json && kubectl -n bakery get configmap orders -o jsonpath='{.data}'; echo
```

A backup in the same house burns with the house. Keep a second one somewhere else, and protect it: it is your customers' data.

So there are four kinds of things, and each one comes back from another place:

| | Comes back from |
|---|---|
| Code and settings | Git |
| Data: orders, customers | The backup, as it was at that hour |
| Keys, passphrases, the CA's key | A safe place outside Git, and outside the cluster. Without the key, encrypted files in Git are only noise |
| Logins that the old cluster gave out | Nowhere. The new cluster doesn't know them: make new ones |

```quiz
The key that opens the encrypted secrets was only stored as a Secret in the cluster. The cluster is lost. What about the passwords in Git?
- [ ] They can be read, they are in Git
- [x] They are lost too
- [ ] Kubernetes makes the key again
> Where is the key when the house has burnt down? Ask this question before the fire.
```

## The order, and the runbook

Each thing needs others to be there first. A pipeline can't deploy into a namespace that doesn't exist, and a backup needs a database. So the way back is almost
always:

1. the platform: namespaces, rights, network;
2. new logins, for example for the pipeline;
3. the programs;
4. the data;
5. **the test**, also of the things that nobody misses at once. A shop that is down makes noise. An alarm that is down doesn't.

Write such a list down while you do it, with the commands, and with the place of each key (never the key itself). That is a **runbook**. Next time, somebody
follows it who is tired and wasn't there today.

```quiz
Which line belongs in a runbook?
- [ ] Passphrase of the state: tea-4711
- [x] The passphrase is in the safe, folder "infra"; Nodira and Sam can open it
- [ ] Ask Sam
> A runbook is read by many people. And Sam may be on holiday.
```

## Clean up

```run
tofu destroy -auto-approve; cd ~
```

Now switch to **Practice**. Something much larger than a bakery is gone.
