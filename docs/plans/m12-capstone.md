# Plan: M12 — Capstone → v0.8

Status: **written on the owner's behalf (2026-12-23), for review.** The owner's conditions: everything runs in
Multipass VMs on the learner's own computer; no cloud account, payment, card, registration or token of an outside
service; order Module 8 → Capstone → Module 6 (cloud, simulated and free). All other points (D68–D80,
project.md §17) were decided by the architect while the owner was away. Nothing is built yet, and no VM was
started for this plan: what is measured, read at a source or only assumed is marked.

Order: M11's labs are all merged. The owner said that the Capstone starts right after them, without asking;
publishing v0.7.0 waits for their yes and doesn't hold up M12. Nothing here may change what v0.7.0 contains: if the
owner wants it published after M12's first merges, the tag goes on the commit that prepared it.

## Goal
The learner joins what Modules 1–8 taught into one system: the shop on Kubernetes, its platform described in
code (OpenTofu), delivered by a pipeline with an image scan and a rollback, its passwords encrypted in Git, its
network closed, served over HTTPS, watched by alerts. At the end the cluster is gone, and they build it all again
from Git and a backup. Five labs, about 6.5 hours. The only new tool is OpenTofu, so 9.1 is a real lesson for it.

**Done when:**
- 9.1–9.5 pass the real-VM cycle `start → check FAIL → solve → check PASS → reset → check FAIL` in `labs-e2e` and
  locally (Windows/HCS); Modules 1–5, 7 and 8 stay green;
- `devlab lint` and shellcheck are green; every lab has `TUTORIAL.md`, `README.md`, 3 hints and `solution/`;
  every tutorial `run` command was run on a real VM as `learner`;
- each lab's wrong solutions fail only their own lines, its other valid solutions pass, and a check killed at
  three moments is repaired by the next one;
- no lab needs an account, card or token of an outside service, and 9.1–9.5 start, solve and check with the VM's
  internet cut (after its first boot);
- `tester` and `code-reviewer` have seen every PR, `security-reviewer` steps 2–4, 6, 7 and the release;
- v0.8.0 is **prepared** (notes, README, packages tested; 9.2 and 9.5 done by hand with the packaged app on
  Windows). It is tagged only after the owner's yes.

## What earlier modules teach, and what is joined here
| Part | Known from | New here |
|---|---|---|
| Deployment, probes, PostgreSQL in the cluster, Ingress | 4.2–4.7 | the shop and its database together |
| Pipeline, registry, deploy | 5.1–5.4, 5.7 | rollback by the pipeline itself; a narrow login for it |
| Scan gate, SOPS + age | 8.5, 8.7 | both in one pipeline |
| Prometheus rules, Alertmanager, pager | 7.4, 7.6 | inside the cluster, behind network rules |
| Firewall thinking | 2.11, 8.1 | NetworkPolicy; HTTPS (left to the Capstone by the owner in M11) |
| Backup and restore | 2.5 | restoring into a new cluster |
| Infrastructure as code | **nothing** | **OpenTofu: a full lesson in 9.1** |

## Decisions
All: *decided on the owner's behalf 2026-12-23, for review.*

**D68 — Format: a small module of five labs.** Module id **9**, folder `labs/09-capstone`, title "Capstone",
ids `9.1-…` to `9.5-…`, last in `course.yaml`. A lab doesn't get the state of the one before (Start restores
`clean`, `DefaultLabEngine.prepareVms`), so each setup builds the reference end of the previous lab; the README
says so. Read in the code: ids may have gaps (6 is missing today), the map takes any module and shows up to five
labs without a "more" button, the linter wants the id to match the folder's module, and `labs-e2e-modules.py`
makes a job for it by itself. **No Java or UI change.** *Instead:* (a) one lab: one mistake costs hours and CI
can't say which part broke; (b) state carried from lab to lab: closer to real life, but an engine change (snapshots
per lab), more disk, and a mistake in 9.1 would spoil 9.4.

**D69 — One new VM, `cap`,** fixed 4 CPU / 4 GB / 25 GB on both profiles, built from the helpers of `ci`. It
still calls its Git server `ci` (`http://ci:3000`), so every known address stays the same. *Instead:* (a) extend
`ci`: its first boot already takes about 20 minutes against a limit of 30, and every existing `ci` would download the
new parts at each Start (D65); (b) `ci` + `k8s` + `mon`: 12 GB.

**D70 — OpenTofu, not Terraform.** OpenTofu is MPL-2.0. Terraform is under BUSL 1.1, which allows production
use except offers that compete with HashiCorp's paid products; a learner's lab is no such offer, so both could be
used, but devlab is open source and shouldn't need a licence judgement. The commands and the language are the same; the
tutorial says so and names both (`tofu` / `terraform`). It also can encrypt its state, which Terraform can't.
*Instead:* Terraform is the better-known name in job adverts.

**D71 — One provider, pinned and offline.** Only `hashicorp/kubernetes`, in OpenTofu's own build. OpenTofu
1.13.13 and the provider 3.6.0 are pinned by SHA-256 in `vm-lib/tofu.sh`, downloaded once into `clean`; the
provider sits in a filesystem mirror, and `/etc/tofu.rc` (`TF_CLI_CONFIG_FILE`) names only that mirror, so
`tofu init` never goes to the internet. The lock file is committed. No third-party modules. *Instead:* k3d or
docker providers (community, and they would manage the cluster under OpenTofu's own state), helm (a second new
tool), random/tls (put passwords and private keys into the state), a Gitea provider (more to learn for little).

**D72 — State in Gitea, encrypted.** Gitea's Terraform state registry (`http` backend with locking), with
OpenTofu's state encryption (`pbkdf2` + `aes_gcm`, `enforced`), passphrase from setup. It is outside the cluster it
describes and shows locks and versions. *Instead:* a local file (no lock, no team); the `kubernetes` backend: lost
with the cluster, but it is the **fallback** if the spike finds Gitea's doesn't work.

**D73 — The app is the real shop, built from source, offline.** `acme/shop` holds `shop-src.tar.gz` of
`apps-v0.6.0` plus two small tests from the lab's `files/`; the pipeline runs Maven against a cached repository
(8.4's way). PostgreSQL runs in the cluster (4.5). *Instead:* packaging the released `shop.jar` is lighter, but
then a commit changes nothing one can see, and there is nothing to test.

**D74 — Who may do what.** People change the platform (`acme/infra`, `tofu apply` by the learner); the pipeline only
delivers the app (`acme/shop`) with the login of the ServiceAccount `deployer`, which may work in the
namespace `shop` only and may not touch quotas, roles or NetworkPolicies there. So a broken pipeline can't
open the network. *Instead:* `tofu apply` in the pipeline: "GitOps", but it needs a cluster-admin login and the
state's passphrase as CI secrets. The README says plainly that the runner itself is as good as root on this VM (D46).

**D75 — Image scan: the system packages.** Trivy with `--pkg-types os` on D61's pinned database. The shop's image
has a jar, and Trivy's Java database (1.5 GB) isn't there (D61); with this option Trivy 0.77.0 switches off its
language analyzers (read in its source). The README says that the libraries in the jar are **not** scanned and how
one would do it at work. *Instead:* 1.5 GB more in every first boot.

**D76 — Monitoring inside the cluster.** Prometheus 3.13.7 and Alertmanager 0.35.1 (the versions of `mon.sh`) as
containers, pinned by index digest, from Docker Hub, then `mirror.gcr.io` (as D67). The pager of 7.6 runs on the
VM. No Grafana or Loki (391 MB more to download, ~0.5 GB of memory; 7.3 and 7.5 teach them). No web page for
Prometheus: it has no login, and a hole for the browser would weaken the lab's own walls; learners use
`kubectl port-forward` with `curl`. *Instead:* `mon.sh`'s services on the VM: they can't reach pods, and there would be no
network rule to write.

**D77 — Network: NetworkPolicies and HTTPS, no ufw.** Default deny in `shop` and `monitoring`, both directions,
plus the few allowed ways; HTTPS at Traefik with a certificate from the lab's own small CA (`openssl`). k3s has a
policy controller on by default. ufw stays out: ports published by Docker go around it, and a default deny can cut
the nodes off from `ci:3000` and lock devlab out; 2.11, 8.1 and 8.8 teach it. *Instead:* cert-manager: three more
images and a new tool. The learner never installs the CA on their own computer; `curl --cacert` inside the VM is enough.

**D78 — How the checks prove it.** As D48/D56/D66: by result. One helper, `hello-repo.sh`, already pushes a check's
commits and takes them back safely, but only for `acme/hello`; it gets settings (repository, image, what to put back in
the cluster) whose defaults are today's values. *Instead:* a copy of 300 delicate lines. Cost: Modules 5 and 8 must run
again for that PR.

**D79 — CI and release.** One Module 9 job, split only above 60 minutes (D42). v0.8.0 is the Capstone, v0.9
Module 6 (simulated and free), v1.0 polish and signing.

**D80 — Limits of time.** No Java change is planned. Two may turn out to be needed, and only the spike decides:
(a) if the first boot takes more than 20 minutes on a good connection after the cuts named in step 2, raise
`MultipassProvider.LAUNCH` (30 → 45 minutes) and the start wait of `LabCycleVmTest` (40 → 55), one small PR for
`senior-developer`; (b) a check is one web request that answers at the end, so no check may take more than **4 minutes**
(the longest so far: about 1.5). A check as a Job would lift that, but changes the engine, the page and the CLI.

## The VM `cap`
| Part | Pin | Download, amd64 |
|---|---|---|
| Docker, k3d, k3s, Gitea, runner, Node.js, tools, base packages | as `ci` | part of `ci`'s measured 1.33 GB |
| **left out:** Go, Jenkins | — | about −0.2 GB (estimate) |
| Trivy with its database, gitleaks, SOPS, age | D60, D61 | in the 1.33 GB |
| Java 21 JDK, Maven (Ubuntu); shop's Maven files with JUnit | Ubuntu; built once | ~250 MB (estimate from `sec`) |
| `eclipse-temurin:21-jre-noble`, `postgres:17-alpine` | D28's digests | ~100 MB (estimate) + 120 MB |
| Prometheus, Alertmanager images | below | 106 + 44 MB |
| OpenTofu, kubernetes provider | below | 35 + 20 MB |

About **1.8 GB** once (estimate). `clean` holds the cluster (one node), Gitea and all images in the cluster's registry.

| Pin | amd64 | arm64 |
|---|---|---|
| `tofu_1.13.13_linux_*.tar.gz` | `a3abfbe70027d0fe860b3c47d8fb4cdc7c306a74cc7ffaf1761cd7a99234088f` | `379df860e3b0961bb78d25762a6ef2b670a461cf40df4da9684221b4d9625a8e` |
| `terraform-provider-kubernetes_3.6.0_linux_*.zip` (github.com/opentofu) | `b4166b0d00a41cd86e84ef6ef9c9979b401f7d0cdf328f846d28b285dd1d0b45` | `8f99dde953cd2f08af356bb0864cf4f21eae5b25a0d9e9f606e12432a3ec246d` |
| `prom/prometheus:v3.13.7` (index) | `51c6c8c4b7866c76507995b1a16559e32ea8e96a75f77aba60d681ff40a973b9` | same |
| `prom/alertmanager:v0.35.1` (index) | `4e3d029e69c7f61dd53a2b31a3dc427a2b81736cffca185c0854075e07969e36` | same |

OpenTofu 1.13.13 also fixes GHSA-3mc8-9hxh-qf8w (1.13.11 fixed GHSA-fcgm-g35j-h6rw). The PR of step 2 checks the
cosign signature of its `SHA256SUMS` (identity `…/opentofu/.github/workflows/release.yml@refs/heads/v1.13`), as D60 does
for Trivy.

**Memory** (4 GB, about 3.9 usable):
| Part | GB | From |
|---|---|---|
| Gitea, runner, Docker, one-node cluster | 1.38 | measured, m11 step 3 |
| shop, 2 replicas | 0.66 | 320–330 MiB each, m8 |
| one more replica during a rollout | 0.33 | as above |
| PostgreSQL | 0.06 | m10 |
| Prometheus, Alertmanager | 0.13 | m10, without containers |
| pipeline: Maven, docker build, Trivy | 0.3 | m11; Maven is an estimate |
| **sum** | **~2.9** | leaves about 1 GB |

- **16 GB computer:** no problem.
- **8 GB computer:** the same 4 GB as Modules 4, 5 and 7, so it runs with a browser and little else. Not tried on
  real hardware (D25); the README says so.

**Disk:** `ci` uses 7.0 GB; `cap` about 9 of 25 GB (estimate).

## The two repositories
```
acme/infra   versions.tf  .terraform.lock.hcl  *.tf        by hand:  tofu plan / apply
             monitoring/{prometheus,rules,alertmanager}.yml (9.4)
acme/shop    pom.xml  src/  Dockerfile  k8s/*.yaml  .sops.yaml  .github/workflows/ci.yml

push to acme/shop → test → build → scan → push image → decrypt | apply → rollout ok? ── no → undo, run is red
```
`https://shop.test` (a name reserved for tests; `127.0.0.1` in the VM's `/etc/hosts`) → k3d's port 443 → Traefik →
shop → PostgreSQL. `k8s.sh` publishes port 80 only; a new setting `DEVLAB_K8S_HTTPS` (default off) adds 443, so the
other modules' clusters don't change. The learner's browser gets only a link to Gitea: the shop has no web page, only
an API, and devlab's links are plain `http`.

## Labs (refined §13 table)
| ID | Level / min | Needs | Start state | Task |
|---|---|---|---|---|
| 9.1-platform-as-code | medium / 75 | 4.3, 5.1 | `acme/infra` with `versions.tf`, the lock file and a README. The cluster has a namespace `shop` that "the old admin" made by hand; in it a ConfigMap `price-list` with a random value that is in no repository | Set up the encrypted state in Gitea. **Import** the namespace; add the namespace `monitoring`, a ResourceQuota and default limits in `shop`, and `deployer` with its Role. Everything on `main`, `tofu plan` says "No changes" |
| 9.2-ship-the-shop | hard / 90 | 9.1, 5.4, 8.5, 8.7 | 9.1's end. `acme/shop` has source, tests, Dockerfile, manifests and a workflow that only tests. The database password is in `~/secrets/db.env`; the age keys (pipeline, teammate) are there | After the tests: build, scan (stop on fixable HIGH/CRITICAL), push, deploy as `deployer`. The password encrypted with SOPS in the repository. If the new version doesn't get ready, the pipeline goes back to the old one and is red |
| 9.3-lock-it-down | hard / 75 | 9.2, 4.7, 8.1 | 9.2's end, plain HTTP, every pod reaches every pod, `/actuator` and `/chaos` are open to everybody | NetworkPolicies in `acme/infra`: default deny in both namespaces, then only the ways of the README's drawing. HTTPS for `shop.test` with a certificate of the lab's CA, its key encrypted in `acme/shop`; from outside only `/` and `/api` |
| 9.4-wake-me-up | hard / 60 | 9.3, 7.6 | 9.3's end. `monitoring.tf` runs Prometheus and Alertmanager with almost empty configuration files; the pager runs on the VM | Scrape every shop pod; alerts "shop is gone" and "more than 5 % errors", at the pager within 2 minutes, resolved again, no page for a hiccup; the network ways this needs, and no more |
| 9.5-rebuild-from-git (B) | boss / 90 | 9.1–9.4 | "The cluster is gone": a new, empty cluster. Git, the state and last night's database backup are left. Four joints are broken (below) | Bring everything back, from the backup too; make sure that next time Git is enough; write `~/runbook.md` |

All labs: VM `cap`. Setup 900 s, check 600 s as the hard limit (target below 4 minutes, D80).

### What each check verifies, and what must fail or pass
**9.1**
- Verifies: (1) from a **fresh clone** of `main` in an empty folder, `init -lockfile=readonly` works and `plan
  -detailed-exitcode` says 0; (2) the namespace `shop` has the same UID as in setup and `price-list` its random value
  (imported, not made again); (3) the state is in Gitea and encrypted (`encrypted_data`, no resource name readable);
  (4) while the check holds the state's lock, a plan is refused; (5) `deployer` can change Deployments in `shop`, and
  can't in `kube-system`, can't change roles, quotas or NetworkPolicies, can't delete the namespace; (6) a pod without
  limits gets them, and one over the quota is refused (server dry run); (7) **drift**: the check changes the quota by hand,
  `plan` says 2, `apply` from the clone puts it back; (8) passphrase and logins are in no commit.
- Must fail: namespace deleted and made again (2); made with `kubectl` and not in code (1, 7); state in a local
  file (1, 3); `ignore_changes` on the quota (7); `cluster-admin` or `edit` for `deployer` (5); code not pushed (1).
- Must pass: one file or many, a module of their own, `for_each`, an `import` block or `tofu import`, variables with
  defaults, `kubernetes_manifest`, more resources than asked, `key_provider` in code or in `TF_ENCRYPTION`.
- Clean-up: the old quota is saved on disk before the change and put back (`trap`, and the next check first); the
  check's lock has its own ID, and the next check removes a lock with that ID only.

**9.2**
- Verifies: newest `main` run green, two replicas with that commit's image, orders survive a new database
  pod; the password is in no commit, image or log, and the encrypted file opens for the pipeline's key and the
  teammate's. Then the check's own commits: (a) a new page `/api/devlab-check/<random>` is live within 5 minutes and no
  request failed meanwhile; (b) a failing test, (c) an old base image: red, nothing new in the registry, the running
  version untouched; (d) a version that starts but never gets ready: red, **the old version answers all the time**, and
  the Deployment is back on the old image; (e) the pipeline's login is `deployer`, not an administrator.
  (b) and (c) are pushed one after the other while (d) is prepared; if the total passes 4 minutes, (b) goes
  (5.7 already tests it) and the tutorial keeps it.
- Must fail: `rollout status || true` (d); a scan after the push, without `--exit-code`, or CRITICAL only (c); a
  tag `latest` with `imagePullPolicy: IfNotPresent` (a); applied by hand (a); `sops decrypt` into the log; one replica
  or `Recreate` (a, d); the admin's kubeconfig as the secret (e).
- Must pass: `rollout undo`, or applying the old commit again; one job or five; `kubectl set image` or a rendered
  manifest; a Dockerfile that builds in a stage, as long as the tests ran; a newer clean base image; Kustomize.
- Clean-up: `hello-repo.sh`'s machinery (D78): main goes back while the workflows are off, then the Deployment as it was
  saved, then the check's images. Until all is back, the state stays on disk.

**9.3**
- Verifies, with the check's own throwaway pods: (1) from a pod in `default` and one in `shop` without the shop's
  label: no answer from shop or PostgreSQL; the same for a listener the check starts in `monitoring`; (2) from the shop's pod: PostgreSQL yes, the internet, the
  Kubernetes API and `ci:3000` no; (3) after new shop pods the shop is ready again (DNS and database are allowed);
  (4) `https://shop.test/api/products` with the CA only: 200, right name, at least 30 days left; (5) over plain HTTP no
  product comes back; (6) `/actuator/prometheus` and `/chaos`, also written as `//actuator` or `/api/../actuator`, not
  from outside; (7) the check deletes the policies, `tofu apply` from a fresh clone brings the same walls back; (8) the
  certificate's and the CA's private keys are in no commit or log in plain.
- Every "no answer" has a counterpart that must answer at the same moment, so a dead shop passes nothing. The check
  waits up to 30 s for a new policy to take effect.
- Must fail: ingress only (2); `0.0.0.0/0` for port 443 (2); policies made with `kubectl` (7); a self-signed certificate
  without the CA, or Traefik's default one (4); `podSelector: {}` as the allowed source (1); the policy without DNS (3).
- Must pass: a redirect or a 404 on HTTP; policies by pod label or by namespace name; one policy or ten; Ingress,
  IngressRoute or Gateway API if it works; RSA or ECDSA; YAML in the infra repository through `kubernetes_manifest`.
- Clean-up: pods by the check's label; policies saved before they are deleted, put back by `kubectl` if `apply` fails.

**9.4**
- Verifies: (1) Prometheus has every shop pod as a target, asked through the API server; after a new pod too;
  (2) the rules with `promtool` and made-up series, as in 7.6: silent for a 20-second hiccup; (3) **real errors**: the check
  switches on 50 % errors in one pod and sends requests: a page within 2 minutes, then "resolved" within 2 minutes after it
  stops; (4) **the shop scaled to 0**: a page; (5) 9.3's walls still stand (a short version of its probes); (6) plan says
  "No changes". (3) and (4) overlap (4 starts when 3's page has come), so the check stays below 4 minutes.
- The trap worth knowing: when all pods are gone, the target is gone too, and `up == 0` never fires; it needs
  `absent(...)`. The tutorial shows `absent` on another example.
- Must fail: only `up == 0` (4); default deny taken away (5); `for: 10m` (3); `send_resolved: false` (3); an alert on
  the count, not the share (2); scraping through the Service, which sees one pod at a time (1).
- Must pass: other alert names, `job` labels, group times; `dns_sd` or Kubernetes discovery (needs its own small Role).
- Clean-up: a systemd timer switches the errors off and the replicas back after 4 minutes, also when the check is
  killed (as `devlab_mon_chaos`); the errors are in one pod's memory only.

**9.5.** The four broken joints, each known from one of the labs before: (1) the state is still **locked** by a run
that died; (2) the state describes a cluster that no longer exists; the learner has to understand the plan, not delete the
state; (3) the pipeline's login is one of the old cluster; (4) the way Prometheus → shop had only been made by hand, so
after the rebuild everything looks fine and **no alert would ever come**.
- Verifies: (1) the orders of the backup (random numbers from setup) over HTTPS; (2) plan "No changes" from a fresh
  clone, Git holds the way that was missing (deleted and applied again); (3) **end to end**: a commit of the check is live
  over HTTPS; then errors → page → resolved, against that new version; (4) short versions of 9.2 (e) and 9.3 (1), (2),
  (5); (5) all secrets still encrypted; (6) `runbook.md` isn't empty (not graded, as 7.7).
- Must fail: walls taken away to get it running; the missing way only by `kubectl`; an empty database; the
  administrator's login in the pipeline; a new local state.
- Must pass: a new state after a clean import; `-refresh-only` first or a plain `apply`; the database restored before or
  after the shop starts.
- Clean-up: as 9.2 and 9.4.

### Hints and tutorials
Three hints each: where to look; which command shows the problem; nearly the whole answer without the values.
The READMEs of 9.3 and 9.5 start with "attack only your own lab machines" (D63): their probes go to pods in this VM only.

| Lab | Tutorial (in a namespace or folder of its own, with another example than the task) |
|---|---|
| 9.1 | Why code instead of commands; provider, resource, `init`, `plan` (reading `+ ~ - -/+`), `apply`; change something by hand and see **drift**; variables, outputs; the state: what is in it, why it is a secret, why it needs a lock; two terminals and a lock; `import`; `destroy`; the lock file; OpenTofu and Terraform; what is different in a real cloud. About 14 steps, 35 minutes |
| 9.2 | A pipeline as a chain of gates; `kubectl auth can-i`; a login with an end date; `rollout status` and its exit code; `rollout undo`, and why it doesn't undo a database change; scanning only the system packages |
| 9.3 | "No policy" means "everything is allowed"; the first default deny breaks DNS; one way at a time; testing from a throwaway pod; what a certificate promises; a CA in three `openssl` commands; TLS in an Ingress |
| 9.4 | Finding targets in a cluster; `absent`; share, not count; the way of an alert through three network rules; why nobody hears a broken alarm |
| 9.5 | Short: order of a rebuild; what is not in Git (keys, data, backups); a stale lock; reading a plan against an empty cluster; a runbook |

## Files
- create: `labs/09-capstone/module.yaml`, `9.1-platform-as-code/` … `9.5-rebuild-from-git/`
- create: `vms/cap.yaml`, `vms/cap-cloud-init.yaml`
- create: `vm-lib/tofu.sh` — OpenTofu, provider mirror, `tofu.rc`, self-test; its own file, so Module 6 can use it
- create: `vm-lib/capstone.sh` — provision and reset of `cap`; the end state of each lab (`devlab_cap_with_infra`,
  `…_pipeline`, `…_walls`, `…_alerts`); check helpers
- change: `vm-lib/hello-repo.sh` (settings, D78), `vm-lib/k8s.sh` (`DEVLAB_K8S_HTTPS`), `vm-lib/gitea.sh` (Go only where
  wanted), `vm-lib/sec.sh` (Maven cache with tests, if asked for), `vm-lib/mon.sh` (the pager's address); each default
  is today's behaviour
- change: `labs/course.yaml` (`id: 9`, `dir: 09-capstone`, `{ en: "Capstone", uz: "Yakuniy loyiha" }`; in step 5),
  `.github/scripts/labs-e2e-modules.py` (owner 9 for the new files and for every helper `cap` sources)
- change: `README.md`, `docs/releases/v0.8.0.md`, `project.md`
- only if D80 asks for it: `MultipassProvider.java`, `LabCycleVmTest.java`

## Steps (one PR each, in order)
1. **project.md and this plan** (architect). *Done when:* the docs PR is merged.
2. **Spike: `cap`** (lab-author; security-reviewer for the downloads). `vms/cap*.yaml`, `tofu.sh`, `capstone.sh`
   (provision, reset), the settings in `k8s.sh`, `gitea.sh`, `sec.sh`, `mon.sh`. Results are written into this plan.

   | | Question | Stop, or fallback |
   |---|---|---|
   | a | Gitea 28.4.0's state registry: save, read, lock, refuse a second lock, `force-unlock`, with encrypted state; a login that may do only this | doesn't work → `kubernetes` backend in `default` (D72) |
   | b | `tofu init/plan/apply` with the VM's internet cut; does `tofu` try to connect anywhere (`strace`)? Is the lock file from the mirror accepted with `-lockfile=readonly`? Can the passphrase be a variable? | tries to go out → block it for the `tofu` commands (no proxy, no DNS name of a registry) and write down what it asked for; if it then doesn't work: only the `kubernetes` provider unpacked by hand (`-plugin-dir`) |
   | c | Do NetworkPolicies work in this one-node k3d cluster, both directions, also pod to pod on the same node? How long until a new one counts? Do probes and Traefik still get through? | not enforced → another policy controller for k3s, pinned; if that fails too, 9.3 is put off, the other labs go on without its walls, and it is written down for the owner |
   | d | Memory: everything of the budget at once, sampled every second for one pipeline and one rollout | below 400 MB available, or any OOM kill → one replica plus a surge; still too little → 5 GB and a note for 8 GB computers |
   | e | First boot: seconds and bytes on `cap`; disk | over 20 min → pull Trivy's database and the images at the same time as the Maven build; then D80 (a) |
   | f | Shop with tests: offline as `gitea-runner`, time and memory; push → live | over 3 min → `-DskipTests` in the image job, tests once |
   | g | Trivy `--pkg-types os` on the shop image, offline: no Java database wanted? Is `eclipse-temurin:21-jre-noble` free of fixable HIGH/CRITICAL in the pinned database? The old base image isn't? | findings in the base → a newer pin or its Alpine variant |
   | h | Pods → the pager on the VM: which address, and can a policy name it? Page and "resolved" times | — |
   | i | Port 443 through k3d; the cluster made again takes how long; does a `kubectl create token` of 30 days live 30 days? | — |
   | j | A test check that sleeps 4 and 6 minutes, started in Chrome, Edge and Firefox and with the CLI: does the answer arrive? | not after 4 → shorter checks; 9.5's in two parts; D80 (b) only as a written proposal |
   | k | `mirror.gcr.io` has both digests of Prometheus and Alertmanager; arm64 images exist | no mirror → Docker Hub only, noted as a risk |
   | l | Restart of the VM, restore of `clean`, a reset on a used VM: all back, also with a new address; guard 200/403 | — |

3. **`hello-repo.sh` with settings** (lab-author; security-reviewer looks at the clean-up; code-reviewer). No change for
   `acme/hello`. *Done when:* Module 5 and Module 8 jobs are green, and their killed-check tests were repeated on 5.7 and 8.7.
4. **Pager, chaos and policy probes for checks** in `capstone.sh` (lab-author), with a killed-check test for each.
5. **Lab 9.1** + `course.yaml` + owners.
6. **Lab 9.2** (security-reviewer: the login, the secrets).
7. **Lab 9.3** (security-reviewer: the walls, the probes, the CA).
8. **Lab 9.4.**
9. **Lab 9.5.**
10. *(Only if needed)* **labs-e2e split** (release-engineer): `9a` = 9.1–9.3, `9b` = 9.4, 9.5, through the part list
    that Module 8's split uses.
11. **Prepare v0.8.0** (release-engineer; security-reviewer: everything since v0.7.0): notes, README (seven modules
    and the Capstone), 9.2 and 9.5 by hand with the packaged app on Windows. **No tag without the owner's yes.**

Every lab step: solved twice, every tutorial command run as `learner`, all "must fail" and "must pass" cases above
tried, the check killed at three moments, setup on a solved VM, once with the internet cut; `tester` and
`code-reviewer` before the merge.

## CI time (estimates; step 5 on measures them)
| Part | Minutes |
|---|---|
| Runner, Multipass, disk clean-up, creating `cap` | 13–18 |
| 9.1 | 4–5 |
| 9.2 | 9–11 |
| 9.3 | 7–8 |
| 9.4 | 9–10 |
| 9.5 | 11–13 |
| **sum** | **53–65** |

Close to D42's 60 minutes, so step 10 is likely; far from the job limit of 120. Disk: one VM of about 9 GB, of 39 GB free.
`solve` has at most 10 minutes in `LabCycleVmTest`; 9.5's is the longest (estimate 6).

## Tests (for `tester`)
- Per lab: the lines "Verifies", "Must fail", "Must pass" and "Clean-up" above are the test list. Each wrong
  solution fails its own lines and no other; an INFO names the reason.
- Kill the check (`kill -KILL`) while main holds its commit, while policies are deleted, while errors are on and while
  the state is locked. The next check passes, and `main`, policies, replicas, lock and registry are as before.
- Learner's work after a killed check (new commits on top) isn't lost.
- `tofu.sh`: wrong SHA-256 of the binary and of the zip refused; a second install does nothing; self-test without internet.
- Defaults: a `k8s`, `ci`, `sec` and `mon` made from this branch behave as before (`k8s` publishes no 443).
- `labs-e2e-modules.py --self-test`; a change of `vm-lib/tofu.sh` selects module 9 only.
- No outside account: `grep` the module for hosts other than the lab's; run a lab with the internet cut.

## What Module 6 can reuse
`vm-lib/tofu.sh` (OpenTofu, pins, offline mirror: a cloud provider is one more zip), the state in Gitea with lock and
encryption, 9.1's tutorial as the base of "Terraform basics" (so 6.4 can go straight to networks and machines), the checks
"plan is empty", "drift is repaired" and "imported, not made again", and the pipeline with a narrow login. Module 6
itself isn't planned here; that it is simulated locally and free is the owner's decision.

## Risks
1. **First boot and memory** are estimates; question d and e of the spike decide. `ci`'s first boot was 1198 s.
2. **Long checks** in one web request (D80, question j).
3. **Gitea's state registry** is young (merged 2026-04-06 for 1.26). Fallback in D72.
4. **NetworkPolicy timing**: a new pod may have no network for a moment, or a new policy may count late, so checks wait
   and try again instead of judging the first answer.
5. **`tofu apply` in a check runs the learner's code.** It runs as `learner`, never as root, in the throwaway VM.
6. **The registry of Terraform** may, by its terms, serve only Terraform (secondary sources; the terms themselves couldn't be
   read). devlab never contacts it: OpenTofu's own provider builds come from GitHub.
7. **arm64** isn't tried on real hardware (D25). All pins have arm64 builds.
8. **Prometheus images** are on Docker Hub (and quay.io with other digests); without the mirror a slow Docker Hub can
   fail the first boot, as in M11.
9. **`acme/hello`'s helper** serves the pipeline labs of Modules 5 and 8; step 3 changes it. Hence its own PR and both modules' full jobs.

## Sources (read 2026-12-23)
[OpenTofu 1.13.13](https://github.com/opentofu/opentofu/releases/tag/v1.13.13) ·
[its advisories](https://github.com/opentofu/opentofu/security/advisories) ·
[its licence](https://raw.githubusercontent.com/opentofu/opentofu/main/LICENSE) ·
[HashiCorp's BSL](https://www.hashicorp.com/en/bsl) ·
[mirror and CLI configuration](https://opentofu.org/docs/cli/config/config-file/) ·
[lock file](https://opentofu.org/docs/language/files/dependency-lock/) ·
[state encryption](https://opentofu.org/docs/language/state/encryption/) ·
[kubernetes backend](https://opentofu.org/docs/language/settings/backends/kubernetes/) ·
[OpenTofu's registry](https://opentofu.org/blog/building-the-opentofu-registry/) ·
[Terraform Registry terms (secondary)](https://www.techtarget.com/searchitoperations/news/366555192/Terraform-Registry-TOS-change-stokes-open-source-ire) ·
[kubernetes provider builds](https://github.com/opentofu/terraform-provider-kubernetes/releases) ·
[Gitea's state registry](https://docs.gitea.com/usage/packages/terraform) and
[its pull request](https://github.com/go-gitea/gitea/pull/36710) ·
[k3s network policy](https://docs.k3s.io/networking/networking-services) ·
[Kubernetes NetworkPolicy](https://kubernetes.io/docs/concepts/services-networking/network-policies/) ·
[Trivy 0.77.0, `run.go`](https://raw.githubusercontent.com/aquasecurity/trivy/v0.77.0/pkg/commands/artifact/run.go) ·
[Prometheus](https://hub.docker.com/v2/repositories/prom/prometheus/tags/v3.13.7) and
[Alertmanager](https://hub.docker.com/v2/repositories/prom/alertmanager/tags/v0.35.1) images
