Until now you gave orders: create this, change that. In this lesson you write down **what there should
be**, and a program does the rest. The program is **OpenTofu**. You build a small tea room with it, in
a folder and a namespace of your own, so the real task stays untouched.

Press **Run it** to try each command in the terminal.

## Why not just kubectl?

You can already make a namespace with one command. So why code? Think of a year later:

| Question | Made by hand | Made from code |
|---|---|---|
| What did we set up? | Somebody remembers, perhaps | It is in the files |
| Who changed it, and why? | Nobody knows | `git log` |
| Is it still like that? | Look at every object | One command compares |
| We need it again, elsewhere | Do it all again, and forget one thing | One command builds |

This is called **infrastructure as code**. You have seen a piece of it: `kubectl apply -f` also takes a
file. OpenTofu goes further. It shows what will happen **before** it happens, it also deletes what you
take out of the code, and it works for thousands of systems: clouds, DNS, databases, Kubernetes.

```quiz
Somebody changed the cluster by hand last week. What tells you?
- [x] A program that compares the cluster with the code
- [ ] The git log
- [ ] Nothing can
> The git log shows changes of the code. A change by hand is in no log.
```

## Read the code

```run
cd ~/practice && cat main.tf
```

Files end in `.tf`. The language is HCL: blocks with a name, and in them `name = value`. Three kinds of
block are here:

| Block | Meaning |
|---|---|
| `terraform` | Settings for the program itself: which provider, which version |
| `provider` | A plugin that can talk to one system, here to Kubernetes, with the login of `kubectl` |
| `resource` | One thing that should exist: its type, a name for use in the code, and its content |

Look at `namespace = kubernetes_namespace_v1.tearoom.metadata[0].name`. That is a **reference**: "the
name of that other resource". So OpenTofu knows that the namespace must come first. You don't write an
order anywhere.

All `.tf` files in a folder belong together. It doesn't matter in which file a block is.

## init: get the plugin

```run
tofu init
```

`init` reads which providers the code wants and puts them into the folder `.terraform`. You run it once
in every new folder, and again when providers or the place of the state change. It changes nothing in
the cluster.

It has also written a file:

```run
cat .terraform.lock.hcl
```

The **lock file** notes the exact version and a checksum of each provider. It belongs in Git: then your
colleague, and you next year, get exactly the same plugin or an error. It has nothing to do with the *lock*
that comes later.

## plan: look before you jump

```run
tofu plan
```

A plan changes nothing. Read it from the end: `Plan: 2 to add, 0 to change, 0 to destroy.` Then look at
the signs in front of the lines:

| Sign | Meaning |
|---|---|
| `+` | Will be made |
| `~` | Will be changed, and stays the same object |
| `-` | Will be deleted |
| `-/+` | Will be deleted **and made again**: everything in it is lost |

`(known after apply)` means: only the cluster can say this, for example the `uid`.

```quiz
In a plan, a database has the sign `-/+`. What do you do?
- [ ] Apply: it is only a change
- [x] Stop: the database would be deleted first, with its data
- [ ] Run the plan again
> This sign is the reason why people read plans.
```

## apply: make it so

`apply` makes the plan again, shows it, and asks. Type `yes`:

```run
tofu apply
```

```run
kubectl -n tearoom get configmap menu -o yaml
```

The tea room exists. What happens if you do it again?

```run
tofu apply
```

`No changes.` You didn't say "create", you said "this should exist", and it does. You can run it a
hundred times.

## Change something

Green tea gets more expensive. Change the code, then look at the plan:

```run
sed -i 's/green-tea = "3"/green-tea = "4"/' main.tf && tofu plan
```

One line has `~`: the ConfigMap stays, one value in it changes. Do it. `-auto-approve` skips the question;
that is fine for practice, at work you read first:

```run
tofu apply -auto-approve
```

Some things can't be changed, only made new. A ConfigMap can't get another name. Try it, only as a
plan:

```run
sed 's/name      = "menu"/name      = "card"/' main.tf > card.tf && mv main.tf main.old && tofu plan; mv main.old main.tf; rm card.tf
```

`-/+`, `must be replaced`, and the line behind it says why: `# forces replacement`. (The command put the old
file back afterwards.)

## Drift

Now somebody helps out, quickly, by hand:

```run
kubectl -n tearoom patch configmap menu --type merge -p '{"data":{"black-tea":"99"}}'
```

The code says 2, the cluster says 99. This is called **drift**. Ask:

```run
tofu plan
```

OpenTofu looks at the real cluster each time, not only at its notes. The plan leads **back to the code**:

```run
tofu apply -auto-approve
```

If the change by hand was right, you do the opposite: write it into the code. Then the plan is empty, too.

```quiz
`tofu plan` says "No changes". What does that prove?
- [ ] There is nothing in the cluster but your code
- [x] Everything that is in your code is like that in the cluster
- [ ] Nobody has ever changed anything
> OpenTofu doesn't see things that were never in its code. A forgotten object stays invisible.
```

## Variables and outputs

A password must not be in the code. A **variable** is a value that comes from outside:

```run
cp later/wifi.tf . && cat wifi.tf
```

`var.wifi_password` uses it. `sensitive` hides the value on the screen. An **output** is the other
direction: a value that OpenTofu shows you at the end.

Where does the value come from? One way is an environment variable named `TF_VAR_` and the name:

```run
export TF_VAR_wifi_password=oolong-for-all
```

```run
tofu apply -auto-approve
```

The plan said `(sensitive value)`, and at the end you see the output `teas`. Without a value and without a
`default` in the code, OpenTofu would ask you.

## The state: OpenTofu's notebook

How does OpenTofu know that the ConfigMap `menu` in the cluster is the block `menu` in your code? It has
written it down:

```run
tofu state list
```

The notes are a file, the **state**. Everything it knows is in there. Really everything:

```run
grep oolong terraform.tfstate
```

There is your password, for everybody who can read the file. `sensitive` hides it only on the screen.

Three things follow from this:

| Rule | Why |
|---|---|
| The state is a **secret** | Passwords are in it in plain text. So never in Git |
| The state must be **shared** | Your colleague without it has an empty notebook, and wants to make everything a second time |
| Only **one** may write at a time | Two at once would destroy each other's notes. So it needs a **lock** |

A file on your laptop can do none of the three.

```quiz
You lose the state, but the cluster is still fine. What does `tofu plan` say?
- [ ] No changes
- [x] It wants to make everything new
- [ ] It deletes everything
> The notebook is empty. `apply` would then fail, because the names are taken. You would have to import everything.
```

## destroy, and from zero again

Before the state moves to a better place, take everything away. `destroy` is the opposite of `apply`:

```run
tofu destroy -auto-approve
```

```run
kubectl get namespace tearoom || echo "gone"
```

It knew the right order: first what is in the namespace, then the namespace. Only what is in the state is
deleted. The notebook is empty now, and you can throw it away:

```run
rm terraform.tfstate terraform.tfstate.backup
```

This was not a sad moment: the code is still there. In a minute, it builds the same tea room again.

## A better place for the state

Gitea can keep a state for you, with a lock. First look at the code for it:

```run
cp later/state.tf . && cat state.tf
```

- **`backend`** says where the state is: at an address of Gitea. OpenTofu locks with `POST` on
  `lock_address`, and unlocks with `DELETE`.
- **`encryption`** closes the state on your computer, **before** it is sent. The `key_provider` makes a key from
  your passphrase, the `method` uses it, and `state` says what for. With `enforced`, OpenTofu refuses to
  save an open state.

Two secrets are missing in the code: the login for Gitea and the passphrase. They are in a file outside every
repository, and only you can read it:

```run
ls -l ~/.config/infra.env && cut -d= -f1 ~/.config/infra.env
```

(You see only the names here, not the values.) A new terminal loads this file by itself. If yours is older than the
file, load it now; it never hurts:

```run
. ~/.config/infra.env
```

The place of the state has changed, so `init` again:

```run
tofu init
```

```run
tofu apply -auto-approve
```

All is back. And what is in Gitea? Get the state, as OpenTofu does:

```run
curl -s -u "$TF_HTTP_USERNAME:$TF_HTTP_PASSWORD" http://ci:3000/api/packages/learner/terraform/state/tearoom | cut -c1-300; echo
```

`encrypted_data` and a lot of letters. Is the password in there?

```run
curl -s -u "$TF_HTTP_USERNAME:$TF_HTTP_PASSWORD" http://ci:3000/api/packages/learner/terraform/state/tearoom | grep oolong || echo "not readable"
```

Gitea keeps **every** version of a state. One that was saved open stays readable. So the encryption comes
first, and then the first `apply`.

One more file can give everything away: a **saved plan** (`tofu plan -out=my.tfplan`) has the state and the
passphrase in it, readable. Never put one into Git.

```quiz
You lose the passphrase. What now?
- [ ] Gitea can open the state
- [x] Nobody can open the state any more
- [ ] `tofu init` makes a new one for the old state
> That is the price. Keep the passphrase where you keep your other important passwords.
```

## Two people, one lock

Your colleague starts an `apply` and then thinks about the question "Do you want to perform these
actions?". Meanwhile you want to work. This plays the colleague: it changes the price and waits for 20
seconds at the question, in the background:

```run
sed -i 's/green-tea = "4"/green-tea = "5"/' main.tf && (sleep 20 | tofu apply -no-color > colleague.log 2>&1 &) ; sleep 5; tofu plan
```

`Error acquiring the state lock`, and below it who has the lock (`Who`), since when (`Created`), and its `ID`.
Nothing is broken. You wait, or you ask the colleague.

After 20 seconds the colleague gives up, and the lock is free again:

```run
sleep 20; tofu plan
```

If a computer dies in the middle, its lock stays. Then, and only when you are **sure** that nobody works any more:
`tofu force-unlock <ID>`.

```run
tofu apply -auto-approve
```

```quiz
You get "Error acquiring the state lock". What is the first thing to do?
- [ ] `tofu force-unlock`
- [x] Find out who holds it, and if they are still working
- [ ] `tofu plan -lock=false`, and then apply
> With two writers at once, the lock would have been for nothing.
```

## import: take over what is there

Somebody made a ConfigMap by hand, long ago:

```run
kubectl -n tearoom create configmap kitchen --from-literal=opens=08:00
```

You could write it into the code now, but `apply` would say that it exists already. OpenTofu has to learn
that this object belongs to this block. That is an **import**:

```run
cp later/kitchen.tf . && cat kitchen.tf
```

The block `import` says: the object with this `id` (`<namespace>/<name>`) is that `resource`. The resource you
write yourself, as the object really is. Now read the plan carefully:

```run
tofu plan
```

`1 to import, 0 to add, 0 to change, 0 to destroy`. This is what you want. If the plan would change something, your code is
not yet what is there. If it wants to **add** the object, it doesn't know it.

```run
tofu apply -auto-approve
```

The object is in the notebook now, and the `import` block has done its work. Take it out: on a new, empty cluster there
is nothing to import, and `apply` would fail.

```run
sed -i '/^import {/,/^}/d' kitchen.tf && tofu plan
```

`No changes`. There is also a command for it, without a block: `tofu import <resource> <id>`.

```quiz
A namespace with important things in it was made by hand. How does it get into your code?
- [x] Write the resource, import it, and check that the plan destroys nothing
- [ ] Delete it, and let `tofu apply` make it
- [ ] Write the resource and run `tofu apply`
```

## A login for a program

A program that works in the cluster gets a login of its own, which may do only its job. In Kubernetes this
takes three objects:

| Object | Meaning |
|---|---|
| **ServiceAccount** | Who: a user that isn't a person |
| **Role** | What: a list of rights in one namespace |
| **RoleBinding** | Who may do what: it joins the two |

```run
cp later/waiter.tf . && cat waiter.tf
```

A rule needs three lists. `verbs` is what: `get`, `list`, `watch` to read; `create`, `update`, `patch`, `delete` to write.
`resources` are the kinds, in the plural. `api_groups` is the family of the kind. Ask the cluster for it:

```run
kubectl api-resources | grep -E '^(NAME|configmaps|deployments|ingresses) '
```

Look at the column APIVERSION. `apps/v1` is the group `apps`. If there is only `v1`, the group has no name: `""`.

```run
tofu apply -auto-approve
```

Test it. `--as` asks in the name of somebody else:

```run
kubectl -n tearoom auth can-i list configmaps --as=system:serviceaccount:tearoom:waiter
```

```run
kubectl -n tearoom auth can-i delete configmaps --as=system:serviceaccount:tearoom:waiter || echo "good"
```

What isn't allowed is forbidden. You never write "not".

```quiz
The waiter tries to read a Secret. The Role says nothing about Secrets. What happens?
- [x] It is refused
- [ ] It works, because nothing forbids it
- [ ] The Role is wrong
```

## What goes into Git

| File | In Git? |
|---|---|
| `*.tf` | Yes, this is the code |
| `.terraform.lock.hcl` | Yes: the same providers for everybody |
| `.terraform/` | No: `tofu init` gets it again |
| `*.tfstate` | **Never**: passwords |
| Login and passphrase | **Never** |

Before a commit, bring the code into the usual form (it prints the files it has changed):

```run
tofu fmt
```

## Terraform, and a real cloud

**Terraform** came first. OpenTofu began as a copy of it in 2023, when Terraform's licence changed; OpenTofu
stays open source. What you have learned works in both:

- The same: the language, `init`, `plan`, `apply`, `import`, `destroy`, the state, the lock. The command is
  `terraform` instead of `tofu`. Job adverts mostly say "Terraform".
- Different: Terraform can't encrypt its state by itself, so there the block `encryption` doesn't exist. And
  each of them gets its providers from a registry of its own.

What is different in a real cloud?

- Another provider, for example `aws` or `google`, and other resources: machines, networks, databases. Everything else
  is as here.
- `apply` can **cost money**, and takes minutes instead of seconds.
- The state is often in the cloud's own storage, with a lock.
- Several people work on it: the plan is shown in the pull request, and a second person reads it before
  anybody applies.
- On this VM, the provider comes from a folder. Normally, `tofu init` downloads it.

```quiz
A company uses Terraform, and you know OpenTofu. What do you have to learn?
- [x] Very little: the command has another name, and the state is protected in another way
- [ ] A new language
- [ ] Nothing works the same
```

## Clean up

```run
tofu destroy -auto-approve
```

The state in Gitea is empty now, but it is still there. Take it away, too:

```run
curl -s -u "$TF_HTTP_USERNAME:$TF_HTTP_PASSWORD" -X DELETE http://ci:3000/api/packages/learner/terraform/state/tearoom && echo "deleted"
```

```run
unset TF_VAR_wifi_password; cd ~
```

The files in `~/practice` can stay: you can use them as an example.

Now switch to **Practice**: the old admin has left a namespace, and nobody knows what he did.
