# Settings, passwords and a database

The shop loses all orders whenever its pod is replaced. The reason: nobody ever told it about the
**PostgreSQL** database that runs next to it, so it uses a small database in its own memory. And
there is a second problem: the database password is typed in plain text into two files that the
whole team can read.

This is in `~/k8s/`:
- `postgres.yaml`: PostgreSQL as a **StatefulSet** (pod `postgres-0`) with a volume for its data,
  and a Service `postgres`, port 5432. The database is named `shop`.
- `shop.yaml`: the shop, as you left it in lab 4.4, with its Service.

The shop is configured with environment variables only: `DB_URL`, `DB_USER`, `DB_PASSWORD` and
`LOG_FORMAT`. Without `DB_URL` it uses the database in memory.

## Your task
In the namespace `default`:

1. Create a **ConfigMap** named **`shop-config`** with
   - `DB_URL` = `jdbc:postgresql://postgres:5432/shop`
   - `LOG_FORMAT` = `plain`
2. Create a **Secret** named **`shop-db`** with the keys **`username`** and **`password`**. Use the
   user and the password that stand in the files now (the database already exists with them).
3. Change the Deployment **`shop`**: `DB_URL` and `LOG_FORMAT` come from the ConfigMap, `DB_USER`
   and `DB_PASSWORD` from the Secret.
4. Change the StatefulSet **`postgres`**: `POSTGRES_USER` and `POSTGRES_PASSWORD` come from the
   Secret.
5. The password must not stand in any Deployment, StatefulSet or ConfigMap any more.

## Done when
- `shop-config` and `shop-db` hold the right values.
- The shop and PostgreSQL read them through references, each variable from the right key, and both run.
- The password is in no Deployment, StatefulSet or ConfigMap, and in none of their annotations
  (`kubectl apply` keeps a copy of your file there).
- An order is stored in PostgreSQL. It is still there after the check has deleted the database pod
  and the shop pod.

## Commands you'll use
`kubectl create configmap … --from-literal=…`, `kubectl create secret generic …`,
`--dry-run=client -o yaml`, `nano`, `kubectl apply -f`, `kubectl get secret … -o yaml`,
`kubectl rollout restart`, `kubectl exec postgres-0 -- psql …`, `kubectl logs`.
