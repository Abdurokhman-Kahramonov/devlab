The same image should run on your laptop, in the test environment and in production. Only its
settings differ, so they don't belong in the image. Kubernetes keeps them in **ConfigMaps**, and
passwords in **Secrets**. In this lesson you create both, hand them to an app, and see how a
database keeps its data. The practice uses names that start with `demo`, so the real task stays
untouched.

Press **Run it** to try each command in the terminal on the right.

## ConfigMap: ordinary settings

A ConfigMap is a named list of keys and values:

```run
kubectl create configmap demo-config --from-literal=color=green --from-literal=language=en
```

```run
kubectl get configmap demo-config -o yaml
```

It also takes whole files (`--from-file=nginx.conf`), which then appear as files inside a container.

```quiz
What belongs in a ConfigMap?
- [x] The address of the database
- [ ] The password of the database
- [ ] The database itself
```

## Secret: passwords and keys

A Secret looks almost the same:

```run
kubectl create secret generic demo-login --from-literal=user=anna --from-literal=password='green tea'
```

```run
kubectl get secret demo-login -o yaml
```

The values look scrambled, but they are only **encoded** (base64), not encrypted. Anyone who may
read the Secret can read the password:

```run
kubectl get secret demo-login -o jsonpath='{.data.password}' | base64 -d; echo
```

So why bother? Because a Secret is a **separate thing**. A team can let everybody read the
Deployments and ConfigMaps, and only a few people the Secrets. And the YAML files of the app can go
into Git without a password in them.

`describe` is careful and shows only the sizes:

```run
kubectl describe secret demo-login
```

```quiz
A colleague pastes a Secret's YAML into a chat: "it's encrypted anyway". Is that safe?
- [x] No: base64 can be decoded by anyone
- [ ] Yes, only the cluster can read it
- [ ] Yes, if the password is long
```

## Give them to a container

The practice app takes one variable from each. Look at the `env` part:

```run
grep -A 12 'env:' ~/practice/demo.yaml
```

`configMapKeyRef` names a ConfigMap and one of its keys; `secretKeyRef` does the same for a Secret.
(With `envFrom` a container gets all keys at once.)

```run
kubectl apply -f ~/practice/demo.yaml && kubectl rollout status deployment/demo
```

```run
kubectl logs deployment/demo
```

If a name or key is wrong, the container can't even start: the pod shows
`CreateContainerConfigError`, and `kubectl describe pod` says what is missing.

```quiz
A pod shows `CreateContainerConfigError`. What is the likely reason?
- [x] It refers to a ConfigMap, a Secret or a key that doesn't exist
- [ ] The image doesn't exist
- [ ] The password is wrong
> A wrong image gives `ImagePullBackOff`. With a wrong password the app starts, then fails by itself.
```

## Change a setting

Change the color:

```run
kubectl patch configmap demo-config -p '{"data":{"color":"blue"}}'
```

```run
kubectl exec deployment/demo -- printenv COLOR
```

Still green! A program gets its environment variables once, when it starts. New values need new
pods:

```run
kubectl rollout restart deployment/demo && kubectl rollout status deployment/demo
```

```run
kubectl logs deployment/demo
```

```quiz
You changed a ConfigMap, but the app still uses the old value. What do you do?
- [x] `kubectl rollout restart` the Deployment
- [ ] Wait a few minutes
- [ ] Delete the ConfigMap
```

## Databases: StatefulSet and volumes

Pods of a Deployment are all alike and can be thrown away. A database can't: its data must survive.
It runs as a **StatefulSet**:

```run
kubectl get statefulset,pods -l app=postgres
```

- Its pod has a **fixed name**, `postgres-0`, also after it was replaced.
- Each pod gets its own disk through a **PersistentVolumeClaim**, "I need 1 GB of storage". The
  cluster provides a volume, and a new `postgres-0` gets the same one again.

```run
kubectl get persistentvolumeclaims
```

`kubectl exec` runs `psql`, which you know from lab 2.7, inside the pod:

```run
kubectl exec postgres-0 -- psql -U shop -d shop -c '\dt'
```

It finds no tables: the shop hasn't used this database yet. That is your task.

PostgreSQL reads `POSTGRES_PASSWORD` **only once**, when its data folder is still empty. Changing
the variable later doesn't change the password in the database.

```quiz
The pod `postgres-0` is deleted. What happens to the data?
- [x] It stays in the volume; the new `postgres-0` gets the same volume
- [ ] It is lost
- [ ] It moves to another pod
```

## Clean up

```run
kubectl delete -f ~/practice/demo.yaml
```

```run
kubectl delete configmap/demo-config secret/demo-login
```

Now switch to **Practice** and connect the shop to its database.
