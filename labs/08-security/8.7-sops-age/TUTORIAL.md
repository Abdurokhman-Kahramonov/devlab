Attack only your own lab machines. Trying the same against someone else's system without
permission is a crime in most countries.

A program needs passwords, and everything else it needs is in Git. In this lesson you learn how the
passwords can be there too, without anybody reading them. You practise with a made-up database
password in a folder of your own, so the real task stays untouched.

Press **Run it** to try each command in the terminal.

## The road of a secret

You have met most of these places already. Each one repairs a problem of the one before:

| Place | Better, because | Still a problem |
|---|---|---|
| In the code | It works | Everybody who reads the code has it, forever |
| In a file `.env`, not in Git | The code is clean | The file is on some laptops, and nobody knows which one is right |
| In a Kubernetes Secret | The app gets it from the cluster | Who made it, and how do you make it again? |
| In a CI secret | The pipeline can use it | Nobody can read it back, and no history says who changed it |
| **Encrypted in Git** | It has a history and a review, like the code | One key has to be kept safe |

The last place doesn't replace the others. The key for it sits in a CI secret, and the result is still
a Kubernetes Secret. But now there is **one** secret to look after, not fifty.

```quiz
The cluster is gone, and you have only the Git repository and one private key. Which place of a
secret lets you build everything again?
- [ ] The Kubernetes Secret
- [ ] The `.env` on a laptop
- [x] Encrypted in Git
> The file is in the repository, and the key opens it.
```

## Base64 is not a lock

A Secret for a database, only printed, not created:

```run
mkdir -p ~/practice && cd ~/practice && kubectl create secret generic db --from-literal=user=shop --from-literal=password=green-tea --dry-run=client -o yaml > db.yaml && cat db.yaml
```

The password looks strange. Is it safe? Ask:

```run
grep password db.yaml | cut -d' ' -f4 | base64 -d; echo
```

**Base64** only writes data in other letters. Nobody needs a key to read it. So this file must
not go into Git.

```quiz
A colleague commits a Secret as YAML: "no problem, it is in base64". What do you do?
- [x] Treat the password as leaked, and make a new one
- [ ] Nothing, base64 is encryption
- [ ] Delete the file in the next commit
> Everybody can turn it back, and Git keeps the old commit (lab 8.6).
```

## Two halves of a key

**age** is a small program that encrypts files. Its keys have two halves:

- the **public** half **closes**. You may give it to everybody.
- the **private** half **opens**. It never leaves its owner.

Make a pair:

```run
age-keygen -o me.key
```

```run
cat me.key
```

The line `AGE-SECRET-KEY-…` is the private half. The line above it, `age1…`, is the public one. You
can always get the public half from the file again:

```run
age-keygen -y me.key
```

Now close something with the public half, and open it with the private one:

```run
echo "the tea is in the blue box" | age -r "$(age-keygen -y me.key)" -a > note.age && cat note.age
```

```run
age -d -i me.key note.age
```

```quiz
You want to send Nodira a secret. What do you need from her?
- [x] Her public key
- [ ] Her private key
- [ ] Both halves
> Only her private half opens what her public half has closed.
```

## SOPS: only the values

age closes a whole file. In Git that is a pity: a change shows as "everything is different".
**SOPS** opens a YAML file, encrypts only the **values** you choose, and lets the names stay.

SOPS reads its rules from the file **`.sops.yaml`**:

```run
printf 'creation_rules:\n  - path_regex: db.*\\.yaml$\n    encrypted_regex: ^(data|stringData)$\n    age: %s\n' "$(age-keygen -y me.key)" > .sops.yaml && cat .sops.yaml
```

| Line | Meaning |
|---|---|
| `path_regex` | For which files this rule is |
| `encrypted_regex` | Which parts to encrypt: everything under `data` and `stringData` |
| `age` | For whom: public keys, with a comma between them |

This file has only public keys in it, so it belongs in Git. Encrypt; `-i` means "in the same file":

```run
sops encrypt -i db.yaml && cat db.yaml
```

You still see that it is a Secret, its name, and that it has a `user` and a `password`. The values are
`ENC[…]`. Below, SOPS has written for which keys it is, and a **mac**: a seal over the content. If
somebody changes the file by hand, SOPS refuses it.

```quiz
Why encrypt only `data` and `stringData`, and not the whole file?
- [x] A person can still see what the file is and which value has changed
- [ ] SOPS can't encrypt more
- [ ] It is safer
```

## Open it again

SOPS needs the private half. It looks in the variable `SOPS_AGE_KEY` (the key itself), or in
`SOPS_AGE_KEY_FILE` (the name of a file with it). Without a key:

```run
sops decrypt db.yaml || echo "it stays closed"
```

A long message: SOPS found no key that fits. With the key:

```run
SOPS_AGE_KEY_FILE=me.key sops decrypt db.yaml
```

It prints the plain text and leaves the file closed. That is important: a plain file on the disk
is a file that somebody commits by mistake.

To change one value, there is no need to open the file at all:

```run
SOPS_AGE_KEY_FILE=me.key sops set db.yaml '["data"]["password"]' "\"$(printf black-tea | base64)\"" && SOPS_AGE_KEY_FILE=me.key sops decrypt --extract '["data"]["password"]' db.yaml | base64 -d; echo
```

`sops edit db.yaml` does the same with an editor.

## A second person

If only one key opens the file, a lost laptop is a disaster. A second pair, for a friend:

```run
age-keygen -o friend.key && sed -i "s/age: .*/&,$(age-keygen -y friend.key)/" .sops.yaml && cat .sops.yaml
```

Can the friend read the file now?

```run
SOPS_AGE_KEY_FILE=friend.key sops decrypt db.yaml || echo "not yet"
```

No. `.sops.yaml` is for **new** files. The old one still has only your key. Somebody who can open it
has to add the new key:

```run
SOPS_AGE_KEY_FILE=me.key sops updatekeys -y db.yaml
```

```run
SOPS_AGE_KEY_FILE=friend.key sops decrypt db.yaml
```

Both can open it, each with their own key. Nobody has to share one.

```quiz
Your friend leaves the company. You take the key out of `.sops.yaml` and run `sops updatekeys`. Is
the password safe from the friend now?
- [ ] Yes, the key doesn't fit any more
- [x] No: the friend's key still opens the old versions in Git, so the password has to change too
- [ ] Yes, Git deletes the old versions
```

## In a pipeline

The pipeline is one more reader. It gets a key of its own: the public half in `.sops.yaml`, the private
half as a CI secret, which arrives as an environment variable. A step for the database could be:

```
- run: sops decrypt db.yaml | kubectl apply -f -
  env:
    SOPS_AGE_KEY: ${{ secrets.SOPS_AGE_KEY }}
```

The `|` gives the plain text directly to `kubectl`. It is in no file, and not in the log. Try the same
by hand, in a namespace of your own:

```run
kubectl create namespace practice
```

```run
SOPS_AGE_KEY="$(cat me.key)" sops decrypt db.yaml | kubectl -n practice apply -f -
```

```run
kubectl -n practice get secret db -o jsonpath='{.data.password}' | base64 -d; echo
```

The only output of the second command was `secret/db created`. That is what everybody may read in the
log.

Two traps:

- A CI server hides the text of its **own** secrets in the log: you see `***`. It doesn't know what
  `sops decrypt` prints. That would be there for everybody.
- A job starts in an empty folder. To read a file of the repository, it needs `actions/checkout`, and
  that has to be the **first** step: it empties the folder before it brings the files.

```quiz
A step runs `sops decrypt db.yaml` alone, "to see if it works". What happens?
- [ ] The log shows `***`
- [x] The password is in the log, and everybody who can see the run can read it
- [ ] The step fails
```

## A login for images

Kubernetes gets images from a private registry only with a login. This is a Secret of a type of its own,
and `kubectl` can write it. Here is one for a registry that doesn't exist:

```run
kubectl create secret docker-registry example --docker-server=registry.example --docker-username=tea --docker-password=green-tea --dry-run=client -o yaml
```

One value, with the key `.dockerconfigjson`. Inside is the file that `docker login` writes, once more in
base64. A pod uses such a Secret if its description names it under `imagePullSecrets`:

```run
kubectl -n production get deployment hello -o jsonpath='{.spec.template.spec.imagePullSecrets}'; echo
```

When the login is wrong or missing, running pods go on. Only the **next** pod fails, with
`ImagePullBackOff`. This is why such a mistake often shows up days later.

```quiz
Somebody deletes the pull Secret by mistake. When do you notice?
- [ ] At once, all pods stop
- [x] When the next pod has to get the image
- [ ] Never
```

## Clean up

```run
kubectl delete namespace practice
```

```run
cd ~ && rm -rf ~/practice
```

Now switch to **Practice**: the cluster has a login that nobody has written down.
