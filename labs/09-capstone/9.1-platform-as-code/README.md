# The platform as code

Acme Tea Co. gets a new shop, on Kubernetes, and this time everything shall be built properly. Five
labs lead there. The first one is the ground under the shop.

The old admin has already begun, in his own way: he made the namespace `shop` by hand and put a price
list in it. Nobody knows what else he wanted. So from today the rule is: what the cluster needs is
**code** in the repository `acme/infra`, and a program compares the code with the cluster.

New here is **OpenTofu**, a program that builds what the code describes (its command is `tofu`). The
tutorial teaches it from zero.

| | |
|---|---|
| Web page | `http://<address of the VM cap>:3000`, user `learner`, password `learner-devlab` |
| Repository | `acme/infra`, your clone is in `~/infra`. You may push to `main` directly |
| In it | `versions.tf` (the provider, and the variable `state_passphrase`), the lock file `.terraform.lock.hcl`, `.gitignore`, a README |
| Address of the state | `http://ci:3000/api/packages/acme/terraform/state/platform` (its lock: the same with `/lock`) |
| Login and passphrase for the state | in `~/.config/infra.env`. A new terminal loads this file by itself. **This is the only place for them** |
| Cluster | your `kubectl` is its administrator, and OpenTofu uses the same login |

## Your task
1. Set up the **state** of `~/infra`: it is stored in Gitea at the address above, with a lock, and
   encrypted with the passphrase. Do this **before** the first `tofu apply`: Gitea keeps every version
   of the state, also an open one.
2. **Import** the namespace `shop` into your code. Don't delete it: nobody has a copy of the price list.
   After the import, take the `import` block out again. It has done its work, and on a new, empty
   cluster it would make `tofu apply` fail.
3. Add the namespace **`monitoring`**. Give both namespaces the label
   `pod-security.kubernetes.io/enforce` with the value `baseline`: then the cluster refuses pods that
   could take over the whole node.
4. Give `shop` its limits:
   - a **ResourceQuota**, the most that all pods together may use: `limits.memory` 2560Mi,
     `requests.memory` 2560Mi, `pods` 10, and `services.loadbalancers` 0, `services.nodeports` 0 (these
     two kinds of Service open ports of the node);
   - a **LimitRange**, the values for a container that brings none: limit 128Mi memory, request 64Mi.
5. Make the login for the pipeline of the next lab: the ServiceAccount **`deployer`** in `shop`, with a
   Role and a RoleBinding. It may do what is in this table, only in `shop`, and nothing else:

   | `deployer` may | With |
   |---|---|
   | read and write (`get`, `list`, `watch`, `create`, `update`, `patch`, `delete`) | Deployments, StatefulSets, Services, ConfigMaps, Secrets, PersistentVolumeClaims, Ingresses, HTTPRoutes, Traefik's IngressRoutes and Middlewares |
   | read (`get`, `list`, `watch`) | Pods, their logs (`pods/log`), ReplicaSets, Events |

6. Commit and push everything to `main`. The state is not in the repository, and no secret is.

You decide about the files, the names of the Role, the quota and so on, and the way: one file or ten.

## Done when
- In a fresh clone of `main`, `tofu init` works, and `tofu plan` finds the state and says "No changes".
- The namespace `shop` is still the old one, with the ConfigMap `price-list` in it.
- The state is in Gitea, and every stored version of it is encrypted.
- While somebody else holds the lock, `tofu plan` is refused.
- `deployer` may do what the table says, and nothing else: it can't change its own rights, the quota, the
  limits, the namespace or NetworkPolicies, can't open a shell in a pod, and in other namespaces it can't even
  read. No other ServiceAccount in `shop` may do more either.
- A container without values gets the defaults, a pod over the quota is refused, and so are a privileged
  pod and one that uses a folder of the node.
- All of this is in your code. The check changes the quota and deletes the LimitRange and the
  RoleBinding of `deployer`; `tofu plan` must see it and `tofu apply` must repair it.
- The token and the passphrase of `infra.env` are in no commit, also not inside a saved plan
  (`tofu plan -out`).

(The check works in a clone of its own and takes everything back. Push before you click Check, and
don't run `tofu` while it works.)

## Commands you'll use
`tofu init`, `tofu plan`, `tofu apply`, `tofu state list`, `tofu fmt`, `kubectl api-resources`,
`kubectl auth can-i … --as=system:serviceaccount:shop:deployer`, `git push`. The page of every resource, with
examples: [the provider's documentation](https://search.opentofu.org/provider/hashicorp/kubernetes/latest).

Write everything with the provider `kubernetes`, which is on this VM. Other providers and ready-made
modules from the internet are not needed here: `tofu init` would have to download them, and in this lab it
gets everything from the VM.

## Good to know: what this protects, and what not
- **The state can be downloaded by anybody** who reaches this Gitea, without a login, because the
  organization `acme` is public. They get only encrypted text. The passphrase is long and random, and
  without it the text is worth nothing. At work, the organization would be private too.
- The token in `infra.env` can only read and write packages (the state is one; images are too). It can't
  push code. But everybody who knows the password of `learner` can do all that you can, and could even
  start a pipeline on this VM. In the lab, everybody knows that password. At work, nobody may.
- **`deployer` protects against mistakes, not against an attacker.** Who has this login can't change the
  platform: its limits, its rights, the other namespaces. But it reads every Secret in `shop`, and because
  it may create Secrets, it can also make itself a login that never ends. It can fill the disk of the node, and
  it can publish pages on port 80, also ones that take visitors away from the shop, or Traefik's own page
  about all routes of the cluster. So treat it like a password.
- The pipeline of these labs runs on the same VM as everything else, and is as good as root there. At
  work, it has a machine of its own.

If the token or the passphrase gets into a commit: in real life you would make a new one. Here, click
**Reset** and start again.
