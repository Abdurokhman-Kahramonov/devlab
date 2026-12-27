# Rebuild from Git

Sam wanted to free some space last night, on the wrong machine. The cluster is gone: the shop, the database, the walls, the alerts. In
its place there is a new, empty one. "No problem," says Sam, "everything is in Git." Now you find out whether that is true.

> **Attack only your own lab machines.** The check tests your walls from inside this VM, and you may do that too. Asking other people's
> machines for open doors is not allowed without their permission, and in many countries it is a crime.

This is what is left:

| | |
|---|---|
| Web page | `http://<address of the VM cap>:3000`, user `learner`, password `learner-devlab` |
| The platform | `acme/infra`, your clone is `~/infra`. As before: change, `tofu plan`, `tofu apply`, push |
| The shop | `acme/shop`, your clone is `~/shop`. The pipeline brings every push to the cluster |
| The **state** of OpenTofu (its notes about what it has built) | In Gitea, encrypted, as you left it. It still describes the old cluster |
| Login and passphrase for the state | `~/.config/infra.env`. A new terminal loads it by itself |
| Key for the encrypted files | `~/secrets/pipeline.key`. The database's password is in `k8s/secret.yaml`, and nowhere else |
| The CA and the certificate | `~/ca` |
| Last night's **backup** | `~/backup/shop-….sql`, a copy of the whole database as SQL commands (made with `pg_dump --clean --if-exists`) |
| The pager | As in lab 9.4: it runs on the VM, and writes into `/var/lib/pager/messages` |

Your `kubectl` is the administrator of the new cluster already. Four things on the way back will stop you or surprise you. You know each of them from
a lab before, and at least one of them keeps quiet.

## Your task
1. **Bring the platform back** with OpenTofu, and **the shop** with its pipeline. Don't take a wall down to get there faster.
2. **Bring the orders back** from the backup.
3. **Make sure that next time Git is enough.** What was only in the old cluster, and what you make by hand today, belongs in a repository.
4. **Test it as if it was real**: a push goes live, and an error wakes you.
5. **Write `~/runbook.md`**: what has to be done, in which order, when this happens again. A **runbook** is the text that somebody reads at 3 in the
   morning, perhaps not you. Don't write passwords into it: write where they are.

Please keep the names of lab 9.1 to 9.4 (namespaces, Deployments, Services, `shop.test`) and the address of the state.

**Don't delete the state** to make an error go away. It would work here, because the new cluster is empty. Do it with a cluster that is alive,
and OpenTofu no longer knows anything that it has built.

## Done when
**The platform**
- Nobody holds the lock of the state. The state is in Gitea at its old address, and every stored version is encrypted.
- `tofu plan` in a fresh clone of `main` says "No changes".
- Nothing in `shop` and `monitoring` was made with `kubectl` only: it is in `acme/infra`, or in `acme/shop`.
- The check deletes all NetworkPolicies, and `tofu apply` from a fresh clone brings all of them back.

**The shop**
- The newest run on `main` is green, and two pods run its image.
- `https://shop.test` works with a certificate of the CA in `~/ca`. Plain HTTP gives out nothing, `/actuator` and `/chaos` are closed from outside.
- The orders of the backup are there, with their numbers.

**The walls and the secrets, as before**
- Nobody reaches more than the drawings of lab 9.3 and 9.4 show, and the way of an alert is open: Prometheus → shop, Prometheus → Alertmanager,
  Alertmanager → pager.
- The logins of the pipeline and of Prometheus and Alertmanager may do no more than before: no roles, no walls, no secrets of other namespaces.
- The secrets in `acme/shop` are encrypted, and the pipeline's key and Nodira's key open them. No password, token, login or private key is in a commit.

**The whole way**
- The check pushes a commit: it is live over HTTPS within 3 minutes, and the pipeline works as `deployer`, not as administrator.
- The check makes errors in this new version: the pager rings within 90 seconds. (That it also hears "resolved" was
  tested in lab 9.4.)

**The runbook**
- `~/runbook.md` isn't empty, and has no secrets in it. Nobody grades the text.

(The check takes **about two minutes**, and longer when your pipeline is slow. Push before you click Check, and run no `tofu` and
no push while it works. It takes its commit back at the end. If it is stopped in the middle, the walls and the errors repair
themselves after a few minutes, and the next check puts back the rest: click Check again. Only when the VM restarts in just that
moment, the walls come back with the next Check, or with your `tofu apply`.)

## Commands you'll use
`tofu plan`, `tofu apply`, `tofu force-unlock`, `kubectl create token`, `kubectl config view`, `kubectl exec -i`, `psql`, `git push`, `curl --cacert`,
`promtool query instant`.

## Good to know
- **Look before you repair.** `kubectl get pods -A`, the page Actions, `tofu plan`: what does each of them say? Write it down, it is the first
  half of your runbook.
- **What is lost, is lost**: the orders since the last backup, everything that Prometheus had measured, and the ConfigMap `price-list` that the old admin
  had made by hand before lab 9.1. It was in no repository and in no backup. You don't have to bring it back.
- The time from the accident until all works again is called **RTO** (recovery time objective, when it is a promise). How much data
  may be lost is the **RPO** (recovery point objective): with one backup every night, up to 24 hours. Look at the clock now, and again at the end.
- **Everything is on one machine here**: Gitea, the state, the keys, the backup, the CA. That's fine for a lab, and wrong in real life: if the
  machine is lost, all of it is lost together. Keys, passphrases and backups belong in a second place too, and two people know where.
- **The backup is your customers' data**, and the file isn't encrypted. Protect it like the database. And play back only a file that you trust:
  SQL that runs as the owner of the database can do anything in it.
- A backup that nobody has ever played back is a hope. Today you know that this one works.
- The login that you give the pipeline ends one day. Yours to decide when: `--duration`. An end date in the runbook helps the next one.
