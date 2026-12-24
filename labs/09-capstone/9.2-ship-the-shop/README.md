# Ship the shop

The ground is ready: the namespace `shop` has its limits, and the login `deployer` waits for its first
job. The shop itself exists only as source code. Its pipeline runs the tests, and then nothing happens.
So on Friday Sam wanted to copy the new version to the cluster by hand, with the administrator's login.
Nodira could just stop him.

Build the rest of the way: from a push to customers who see the change, in less than three minutes. And
when a version is bad, the way must stop by itself, before anybody notices.

| | |
|---|---|
| Web page | `http://<address of the VM cap>:3000`, user `learner`, password `learner-devlab` |
| Repository | `acme/shop`, your clone is in `~/shop`. You may push to `main` directly |
| In it | The source and two tests, a `Dockerfile`, `k8s/postgres.yaml` (the database), `k8s/shop.yaml` (Deployment, Service, Ingress), the public keys in `keys/`, and `.github/workflows/ci.yml` with the job `test` |
| The shop | `http://shop.test`, inside the VM: `curl http://shop.test/api/products` |
| Registry | `ci:3000`. The secret `REGISTRY_TOKEN` of the repository is there already: a token of the account `pipeline`, which may only write packages |
| Cluster | The platform of lab 9.1. The pipeline works there as `deployer`; your own `kubectl` is the administrator |
| Password of the database | `~/secrets/db.env`: `username` and `password`. The manifests expect the Secret `shop-db` with these two keys |
| Key of the pipeline | `~/secrets/pipeline.key`, an age key. Its public half is `keys/pipeline.pub`; `keys/nodira.pub` is Nodira's |
| On the runner | Maven, Docker, Trivy, SOPS, `kubectl`. Everything Maven needs is on the VM too, but not inside `docker build`: there it would download everything again at every push. So build the jar first |

Please keep these names, the next labs use them: the Deployment `shop` with the shop as its **first** container,
the StatefulSet `postgres`, the Secret `shop-db` in the file `k8s/secret.yaml`, the file `Dockerfile` in the root of
the repository, the image
`ci:3000/acme/shop:<commit>` with the **whole** commit as its tag. The base image stays one that is based on
Ubuntu.

## Your task
1. Give the pipeline its **login for the cluster**: a kubeconfig with a token of `deployer` that has an end
   date (30 days are fine), as a secret of the repository. Not your own kubeconfig: that one is the
   administrator's.
2. Put the database's password into the repository, **encrypted** with SOPS, as the Secret `shop-db` in
   `k8s/secret.yaml`. The pipeline's key and Nodira's key can both open it. The pipeline decrypts it and
   brings it to the cluster at every push.
3. Extend the pipeline. After the tests, and only if they are green, it
   - **builds** the shop and its image,
   - **scans** the image with Trivy, only the packages of the system (`--pkg-types os`), and **stops** when there is
     a hole that is HIGH or CRITICAL and has a fix,
   - **pushes** the image,
   - **deploys** the database and the shop to the namespace `shop`.
4. Build the **way back**: if the new version isn't ready after **60 seconds**, the pipeline brings the old
   version back, and the run is red.

One job or five in `ci.yml`, other tools for the same work: you decide.

## Done when
- The newest run on `main` is green, and the shop runs with two replicas from the image of this commit
  and answers on `http://shop.test`.
- `k8s/secret.yaml` is encrypted, both keys open it, and what is in it gets to the cluster through the pipeline.
- An order that somebody has placed is still there after the database got a new pod.
- The pipeline works as `deployer`. No login without an end date (a Secret of the type
  `kubernetes.io/service-account-token`) is in the namespace `shop`.
- A push is live within 3 minutes, and no customer's request fails meanwhile.
- An image with an old package is stopped, also when its worst hole is only HIGH: the run is red, nothing
  new is in the registry, not even under another name, and the old version runs on.
- A version that starts but never gets ready is taken back: the run is red, the old version answers all
  the time, and the Deployment asks for the old image again.
- The database's password, private age keys and logins for the cluster are in no commit, in no log of a run and not
  in the image; the password and the keys also not in base64. A force push doesn't help: the server keeps the old commit.

(The check pushes three commits of its own to `main` and takes everything back, also in the cluster. That
takes **four to five minutes**. Push before you click Check, and don't push or deploy while it runs. The check doesn't
send a commit with a red test, but your pipeline has to stop there too: try it.)

## Commands you'll use
`kubectl create token`, `kubectl config view --raw --minify`, `kubectl create secret generic … --from-env-file
--dry-run=client -o yaml`, `sops encrypt`, `sops decrypt`, `trivy image`, `docker build`, `docker push`,
`kubectl apply`, `kubectl rollout status`, `kubectl rollout undo`, `jq`, `git push`; the web page for the
secrets (repository → Settings → Actions → Secrets).

## Good to know: what this protects, and what not
- **`deployer` protects against mistakes, not against an attacker.** It can't change the platform or other
  namespaces. But it reads every Secret in `shop`, and because it may create Secrets, it can make itself a login
  that never ends. The end date of your token limits the damage of a token that gets lost, not of an attacker who
  has already used it.
- **The runner is as good as root on this VM**: it may use Docker. Who can push to `main` can write a workflow that reads
  every secret of the pipeline. In the lab everybody knows your password; at work, nobody may, `main` is
  protected, and the runner is a machine of its own.
- The token in `REGISTRY_TOKEN` can't push code. But it can write and delete every package of `acme`, and the state of
  lab 9.1 is one of them.
- **The scan sees only the system packages of the image**, not the Java libraries in `shop.jar`. For those, Trivy
  needs another database of about 1.5 GB, which is not on this VM. At work, leave out `--pkg-types os`, or let a second
  tool read `pom.xml`. A green scan never means "no holes", only "none that this list knew today".
- **The way back brings back the program, not the data.** If a new version has changed the tables, the old one has to
  live with the new tables.

If a secret gets into a commit or a log: in real life you would make a new one. Here, click **Reset** and
start again.
