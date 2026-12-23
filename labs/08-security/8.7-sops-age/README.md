# Keep secrets in Git, encrypted

Attack only your own lab machines. Trying the same against someone else's system without
permission is a crime in most countries.

The registry of Acme Tea Co. is private now. The cluster needs a login to get its images, and it has
one: the old admin typed it in by hand. Then he left. If the cluster is lost tomorrow, one file on
one computer is all there is: the login is not in Git, because "secrets don't belong in Git".

That is only half true. **Encrypted** secrets do. Put the login into the repository so that only two
can read it, the pipeline and your colleague Nodira, and let the pipeline bring it to the cluster.

| | |
|---|---|
| Web page | `http://<address of the VM ci>:3000`, user `learner`, password `learner-devlab` |
| Repository | `acme/hello`; your clone is in `~/hello`. You may push to `main` directly |
| Pipeline | `.github/workflows/ci.yml`: tests, builds `ci:3000/acme/hello:<commit>`, and the job `deploy` brings it to production |
| Cluster | Namespace `production`. The Deployment `hello` gets its image with the Secret `registry`, of the type `kubernetes.io/dockerconfigjson` |
| The login | In `~/secrets/registry.env`: registry, user, token. The token is still good, don't change it |
| Nodira's public key | In the repository: `keys/nodira.pub` |
| Tools | **age** and **SOPS**, installed for you and for the pipeline |

## Your task
1. Make an **age key** for the pipeline. Store the private half as the secret **`SOPS_AGE_KEY`** of the
   repository `acme/hello`. It must never be in Git.
2. Write **`.sops.yaml`** in the root of the repository. For files in the folder
   `k8s/` (you make it), SOPS shall encrypt only the values under **`data`** and **`stringData`**, for
   two keys: the pipeline's and Nodira's.
3. Write the Secret `registry` with the login into **`k8s/registry.yaml`**, **encrypt it**, and only then
   commit it.
4. Change the job **`deploy`**: before the new image is set, it decrypts `k8s/registry.yaml` and applies
   it to the cluster. The decrypted text must not be in the log.

## Done when
- The newest run on `main` is green.
- `k8s/registry.yaml` on `main` is the Secret `registry` with the login from `registry.env`. Its values
  are encrypted, its names are readable, and Nodira can decrypt it.
- `sops encrypt` without any option treats the next version of this file the same way, because of
  `.sops.yaml`.
- The Secret in the cluster holds this login, a new pod gets the image with it, and the registry is
  still private.
- A newly encrypted value that is pushed to `main` is in the cluster within 3 minutes.
- The token and any `AGE-SECRET-KEY-` are in no commit and in no log of a run, also not in base64. A
  force push doesn't help: the server keeps the old commit.

(The check pushes a commit of its own to `main` and takes it back, also in the cluster. Pull and push
before you click Check, and don't push while it runs.)

## Commands you'll use
`age-keygen`, `kubectl create secret docker-registry … --dry-run=client -o yaml`, `sops encrypt`,
`sops decrypt`, `kubectl apply -f -`, `nano`, `git push`; the web page for the secret.

If the token gets into a commit by mistake: in real life you would make a new one. Here, click
**Reset** and start again.
