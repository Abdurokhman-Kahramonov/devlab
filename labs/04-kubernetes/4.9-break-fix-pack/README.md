# Boss: four broken apps

Monday morning. Over the weekend somebody "cleaned up" the namespace **`prod`**, and now none of its
four apps works. Only the database was left alone, and it holds real orders. You are the one who
knows Kubernetes.

In the namespace `prod`:

| App | What it is | Service |
|---|---|---|
| `shop` | the shop (Java), with its data in PostgreSQL | `http://shop/` |
| `hello` | the greeting app | `http://hello/` |
| `web` | the company's home page (nginx) | `http://web/` |
| `report` | writes a line into its log every minute | none |
| `postgres` | the database of the shop, a StatefulSet with a volume. **Not broken.** | `postgres`, port 5432 |

The files that were used are in `~/k8s/`, one for each app. Passwords aren't in them: the shop takes
its login from the Secret `shop-db`, PostgreSQL from the Secret `postgres-login`. Nobody touched
PostgreSQL or its Secret. `~/k8s/RELEASES.md` says which versions are released.

Each app has **one** fault, and each fault is of a different kind.

## Your task
1. Find the cause of each fault and fix it. Repair what is there; don't replace an app by something
   else, and don't delete the database or its volume.
2. The files in `~/k8s/` should be right too in the end, or the next `kubectl apply` breaks it all
   again. (The check doesn't look at them.)
3. Write down for each app what you saw, what the cause was and how you fixed it, in
   `~/answers/notes.md`.

## Done when
- `shop`, `hello`, `web`, `report` and `postgres` are all ready, and none of their containers
  restarts while the check watches for 20 seconds.
- `http://shop/api/products`, `http://hello/` and `http://web/` answer from inside the cluster, and
  `http://shop/api/orders` lists the orders from PostgreSQL.
- Every app runs its released image.
- `report` asks for some CPU, but for less than one: it only writes a line every minute.
- All orders are still in the database, in the same volume as before.
- The notes aren't checked, but the check reminds you if they're missing.

## Commands you'll use
`kubectl get pods,services -n prod`, `kubectl describe pod -n prod …`,
`kubectl logs -n prod … --previous`, `kubectl get events -n prod`,
`kubectl describe service -n prod …`, `kubectl get secret -n prod … -o yaml`,
`kubectl edit`, `kubectl apply -f`, `kubectl rollout restart`.
