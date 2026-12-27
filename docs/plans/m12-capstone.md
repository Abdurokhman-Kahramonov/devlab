# Plan: M12 — Capstone → v0.8

**Done (2026-12-27):** v0.8.0 released, with the owner's yes of 2026-12-24. D68–D80 and D93 are still for the owner's review.

Status: **written on the owner's behalf (2026-12-23), for review.** The owner's conditions: everything runs in
Multipass VMs on the learner's own computer; no cloud account, payment, card, registration or token of an outside
service; order Module 8 → Capstone → Module 6 (cloud, simulated and free). All other points (D68–D80,
project.md §17) were decided by the architect while the owner was away. **State:** all steps are done; the results are
below each step. What is measured, read at a source or only assumed is marked.

Order: M11's labs are all merged. The owner said that the Capstone starts right after them, without asking.
v0.7.0 was published on 2026-12-23, after their yes. Its preparation (PR #100) was merged before
step 2 of this plan, and the tag is on f8dce65, so it has nothing of M12's code in it.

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
`tofu init` never asks a provider registry. (A registry *module* in the code would still make it ask the internet: the
labs use none, and 9.1's README says so.) The lock file is committed; setup's copy has the checksums (`h1:`) of both CPU
types, because `init` from a mirror writes only its own. No third-party modules. *Instead:* k3d or
docker providers (community, and they would manage the cluster under OpenTofu's own state), helm (a second new
tool), random/tls (put passwords and private keys into the state), a Gitea provider (more to learn for little).

**D72 — State in Gitea, encrypted.** Gitea's Terraform state registry (`http` backend with locking), with
OpenTofu's state encryption (`pbkdf2` + `aes_gcm`, `enforced`), passphrase from setup. It is outside the cluster it
describes and shows locks and versions. **Where the values are:** setup writes one file, `~/.config/infra.env` (owner
`learner`, mode 600), with `TF_HTTP_USERNAME`, `TF_HTTP_PASSWORD` (a Gitea token of the learner that may only read and
write packages) and `TF_VAR_state_passphrase`, random at every setup; `versions.tf` already declares that variable as
sensitive. The learner's shell loads the file, and so does the check, as the user `learner`, before each `tofu`. The
READMEs name it as the only place for such values; whoever prefers `TF_ENCRYPTION` puts it there too. **What this doesn't protect
against:** somebody who logs in to Gitea with the learner's password, which everybody knows (D46, D51), can push code and
run a workflow as the runner, and that is as good as root on this VM. 9.1's README says so. *Instead:* a local file (no
lock, no team); the `kubernetes` backend: lost with the cluster. The spike showed that Gitea's works, so no fallback is needed.

**D73 — The app is the real shop, built from source, offline.** `acme/shop` holds `shop-src.tar.gz` of
`apps-v0.6.0` plus two small tests (from `capstone.sh`); the pipeline runs Maven against a cached repository
(8.4's way). PostgreSQL runs in the cluster (4.5). *Instead:* packaging the released `shop.jar` is lighter, but
then a commit changes nothing one can see, and there is nothing to test.

**D74 — Who may do what.** People change the platform (`acme/infra`, `tofu apply` by the learner); the pipeline only
delivers the app (`acme/shop`) with the login of the ServiceAccount `deployer`, which may work in the
namespace `shop` only and may not touch quotas, roles or NetworkPolicies there. The namespace `shop` carries
`pod-security.kubernetes.io/enforce: baseline` in 9.1's code (as `hello-repo.sh` does for Module 5): otherwise the login
could start a privileged pod or mount the node's disk and be root on the node. No ServiceAccount in `shop` may do more
than `deployer`, because whoever can start a pod can use any of them.
- *The Role covers:* Deployments, StatefulSets, Services, ConfigMaps, Secrets, PersistentVolumeClaims, Ingresses,
  Traefik's IngressRoutes and Middlewares, HTTPRoutes (read and write); pods, their logs, ReplicaSets and events (read).
  *Not:* the namespace itself, quotas, LimitRanges, Roles, RoleBindings, ServiceAccounts and their tokens,
  NetworkPolicies, `pods/exec`.
- *What stays possible, and the README says so:* the login reads every Secret of `shop`; because it may create Secrets, it
  can make a token of any ServiceAccount there, its own too, that has no end date (a Secret of the type
  `kubernetes.io/service-account-token`); it can publish Traefik's own read-only API (`api@internal`) with an IngressRoute
  (tried on the VM: it answers 200 and shows the routes of all namespaces); and it can give its pods the labels
  that a NetworkPolicy lets through; it can publish any other route on port 80, and fill the node's disk with volumes. It protects against mistakes, not against an attacker. The runner itself is as good as root on
  this VM (D46): the state's passphrase, the administrator's kubeconfig, the age keys and the CA's key are all readable
  for it. At work, the runner is another machine.

**What the labs must take care of** (from the security review of step 2):
- *9.1:* the passphrase has at least 128 random bits; `infra.env` is written as `learner` with `umask 077` from the start and
  never shown; the check looks at **every stored version** of the state, because Gitea gives an old open one to everybody;
  `tofu` runs as `learner` with `TF_CLI_CONFIG_FILE` set (`runuser` doesn't read `/etc/environment`), and its output, the
  plan and `tofu show -json` go to a folder for root only. The quota also has `services.loadbalancers` and `services.nodeports`
  at 0 (tried: k3s starts a pod with a port of the node for a LoadBalancer), and `baseline` is on `monitoring` too. The check doesn't claim that tokens are out of reach.
- *9.2:* the pipeline gets a registry token of its own, not the learner's.
- *9.3:* every Ingress names its host; pods can't reach Gitea; Traefik's API isn't published to the outside (above): close
  `api@internal` or test it. A Middleware `forwardAuth` makes Traefik call any address, so around the NetworkPolicies of `shop`.
- *9.4:* the text of a page comes from pods: a check never runs or prints it as it is.

*Instead:* `tofu apply` in the pipeline: "GitOps", but it needs a cluster-admin login and the state's passphrase as CI secrets.

**D75 — Image scan: the system packages.** Trivy with `--pkg-types os` on D61's pinned database. The shop's image
has a jar, and Trivy's Java database (1.5 GB) isn't there (D61); with this option Trivy 0.77.0 switches off its
language analyzers (read in its source). The README says that the libraries in the jar are **not** scanned and how
one would do it at work. *Instead:* 1.5 GB more in every first boot.
**The base image is `eclipse-temurin:21-jre-jammy`** (Ubuntu 22.04), pinned by index digest in `capstone.sh`, not D28's
`21-jre-noble`: the spike found 5 HIGH findings with a fix in noble's pin and still 2 in the newest noble, so a correct pipeline
would always be red. Jammy has none, and the Dockerfile stays an Ubuntu one. Ubuntu supports 22.04 until April 2027; at
every bump of the database or the image, `devlab_cap_selftest` says whether the premise still holds. *Instead:* an ignore
list (teaches the wrong habit first), or noble with `apt upgrade` (no pin, and no internet in the pipeline).

**D76 — Monitoring inside the cluster.** Prometheus 3.13.7 and Alertmanager 0.35.1 (the versions of `mon.sh`) as
containers, pinned by index digest, from Docker Hub, then `mirror.gcr.io` (as D67). The pager of 7.6 runs on the
VM; here it listens only on the gateway of the cluster's Docker network, `172.28.0.1:9095`, and starts after Docker (today
it is fixed to `127.0.0.1`, which no pod can reach). Docker would give the gateway the address `172.28.1.0`; the setting
`DEVLAB_K8S_GATEWAY` makes it `172.28.0.1` on `cap` only. systemd lets only that network talk to the pager
(not the VM itself: Docker gives such a request the `eth0` address; the pager is read through its file). Gitea has the same address, so the NetworkPolicy names address **and** port.
No Grafana or Loki (391 MB more to download, ~0.5 GB of memory; 7.3 and 7.5 teach them). No web page for
Prometheus: it has no login, and a hole for the browser would weaken the lab's own walls; learners use
`kubectl port-forward` with `curl`. *Instead:* `mon.sh`'s services on the VM: they can't reach pods, and there would be no
network rule to write.

**D77 — Network: NetworkPolicies and HTTPS, no ufw.** Default deny in `shop` and `monitoring`, both directions,
plus the few allowed ways; HTTPS at Traefik with a certificate from the lab's own small CA (`openssl`). The learner makes
the CA in 9.3, at paths the README fixes: `~/ca/ca.key` (mode 600, never in Git, not even encrypted) and `~/ca/ca.crt`;
the server's certificate and key go into the Secret `shop-tls`, encrypted with SOPS as `k8s/tls.yaml` in `acme/shop`.
k3s has a policy controller on by default. ufw stays out: ports published by Docker go around it, and a default deny can cut
the nodes off from `ci:3000` and lock devlab out; 2.11, 8.1 and 8.8 teach it. *Instead:* cert-manager: three more
images and a new tool. The learner never installs the CA on their own computer; `curl --cacert` inside the VM is enough.

**D78 — How the checks prove it.** As D48/D56/D66: by result. One helper, `hello-repo.sh`, already pushes a check's
commits and takes them back safely, but only for `acme/hello`; it gets settings (repository, image, what to put back in
the cluster) whose defaults are today's values. *Instead:* a copy of 300 delicate lines. Cost: Modules 5 and 8 must run
again for that PR.

**D79 — CI and release.** One Module 9 job, split only above 60 minutes (D42). v0.8.0 is the Capstone, v0.9
Module 6 (simulated and free), v1.0 polish and signing.

**D80 — Limits of time.** No Java change is needed: the spike's first boots took 10 to 18 minutes, and answers after 5 and 8
minutes arrive (step 2, e and j). What had been planned if not:
(a) if the first boot takes more than 20 minutes on a good connection after the cuts named in step 2, raise
`MultipassProvider.LAUNCH` (30 → 45 minutes), `JobController.SSE_TIMEOUT` (45 → 60, or the log on the page ends before
the job) and both waits of `LabCycleVmTest` (start and reset, 40 → 55), one small PR for `senior-developer`; (b) a check
is one web request that answers at the end. The longest today is 4.6's, "two to five minutes" (4.4: two to three, 7.7:
two, 8.8: one to three). So a **solved** lab's check takes at most **5 minutes**, and its waits add up to less than
**8 minutes** when everything is as slow as the README allows; the script's limit stays 600 s. The spike's question j
confirmed both numbers. When one step fails, the steps that need it are skipped with an INFO, so a failing check is shorter. A
check as a Job would lift the limit, but changes the engine, the page and the CLI.

| Check (estimates in s) | Steps | Solved | At worst |
|---|---|---|---|
| 9.1 (measured: 24 at most) | fresh clone and plan 20, state and lock 10, rights and quota 10, drift: plan, apply, plan 30 | 70 | 150 |
| 9.2 (measured: 223 to 252, up to 321 on a computer under load, see step 6) | state of things 10, commit (a) live 90, proof of (c)'s finding 10, commit (c) red 45, commit (d) red and back 110, main back 20 | 285 | 470 |
| 9.3 (measured: 29 to 33, see step 7) | probes 40, new shop pods 45, HTTPS 10, policies deleted, applied, probed 45 | 140 | 260 |
| 9.4 (measured: 120 to 184, see step 8) | targets and rules 15, made-up numbers 10, probes and plan 40, errors → page 45, → resolved 45, scaled to 0 → page 50 (step 4: 34 and 40 measured), back up and in Prometheus 40 | 245 | 460 |
| 9.5 (measured: 101 to 141, see step 9) | plan, state, rights, orders, secrets 35, policies deleted and applied 25, commit live 90 (the walls are probed during its tests), watched 10, errors → page 45, clean-up with main back 20 | 225 | 430 |

Measured in the spike for single steps: (a) live 40 s, (c) red 31 s, (d) red and back 92 s, page 30 s, resolved 30 s,
"shop is gone" 30 s and 20 s back. So the budgets have room; the table stays until the real checks are timed.

## The VM `cap`
| Part | Pin | Download, amd64 |
|---|---|---|
| Docker, k3d, k3s, Gitea, runner, Node.js, tools, base packages | as `ci` | part of `ci`'s measured 1.33 GB |
| **left out:** Go, Jenkins, D28's noble Java image | — | — |
| Trivy with its database, gitleaks, SOPS, age | D60, D61 | in the 1.33 GB |
| Java 21 JDK, Maven (Ubuntu); shop's Maven files with JUnit | Ubuntu; built once | 148 + 316 MB (measured) |
| `eclipse-temurin:21-jre-jammy` | `c49679030e6d840bd2ec87f6f0fe4bef44f788db4b80128c2b09f71563aa1a7f` (index; amd64 and arm64) | 103 MB |
| `postgres:17-alpine` | D28's digest | 120 MB |
| Prometheus, Alertmanager images | below | 106 + 44 MB |
| OpenTofu, kubernetes provider | below | 35 + 20 MB |

**1.8 to 2.0 GB** once (measured, three first boots). `clean` holds the cluster (one node), Gitea and all images in the cluster's registry. The
Temurin image stays in Docker itself, for `docker build` in the pipeline; `k8s.sh`'s setting `DEVLAB_K8S_JAVA=no` leaves
out the noble one, which `devlab_k8s_images` pulls and removes elsewhere. No second Java image is downloaded for the "old image" of 9.2: the check plants
an old package version (below). `promtool` and `amtool` are copied out of the pinned images onto the VM
(no extra download), so a check can test rules also when no Prometheus pod runs.

| Pin | amd64 | arm64 |
|---|---|---|
| `tofu_1.13.13_linux_*.tar.gz` | `a3abfbe70027d0fe860b3c47d8fb4cdc7c306a74cc7ffaf1761cd7a99234088f` | `379df860e3b0961bb78d25762a6ef2b670a461cf40df4da9684221b4d9625a8e` |
| `terraform-provider-kubernetes_3.6.0_linux_*.zip` (github.com/opentofu) | `b4166b0d00a41cd86e84ef6ef9c9979b401f7d0cdf328f846d28b285dd1d0b45` | `8f99dde953cd2f08af356bb0864cf4f21eae5b25a0d9e9f606e12432a3ec246d` |
| `prom/prometheus:v3.13.7` (index) | `51c6c8c4b7866c76507995b1a16559e32ea8e96a75f77aba60d681ff40a973b9` | same |
| `prom/alertmanager:v0.35.1` (index) | `4e3d029e69c7f61dd53a2b31a3dc427a2b81736cffca185c0854075e07969e36` | same |

OpenTofu 1.13.13 also fixes GHSA-3mc8-9hxh-qf8w (1.13.11 fixed GHSA-fcgm-g35j-h6rw). The cosign
signature of its `SHA256SUMS` was checked in step 2 with cosign 3.1.7 inside the VM: "Verified OK" (identity `…/opentofu/.github/workflows/release.yml@refs/heads/v1.13`), as D60 does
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
| **sum** | **~2.9** | leaves about 1 GB: the spike measured 1043 MB available at the lowest moment |

- **16 GB computer:** no problem.
- **8 GB computer:** the same 4 GB as Modules 4, 5 and 7, so it runs with a browser and little else. Not tried on
  real hardware (D25); the README says so.

**Disk:** `ci` uses 7.0 GB; `cap` 7.8 of 25 GB (measured) in `clean`.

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
| 9.1-platform-as-code | medium / 75 | 4.3, 5.1 | `acme/infra` with `versions.tf`, the lock file and a README. The cluster has a namespace `shop` that "the old admin" made by hand; in it a ConfigMap `price-list` with a random value that is in no repository | Set up the encrypted state in Gitea. **Import** the namespace; add the namespace `monitoring`, the pod-security label, a ResourceQuota and default limits in `shop` (numbers below), and `deployer` with its Role. Everything on `main`, `tofu plan` says "No changes" |
| 9.2-ship-the-shop | hard / 90 | 9.1, 5.4, 8.5, 8.7 | 9.1's end. `acme/shop` has source, tests, Dockerfile, manifests and a workflow that only tests. The database password is in `~/secrets/db.env`; the age keys (pipeline, teammate) are there | After the tests: build, scan (stop on fixable HIGH/CRITICAL), push, deploy as `deployer`. The password encrypted with SOPS in the repository. If the new version isn't ready after **60 seconds**, the pipeline goes back to the old one and is red. A push is live within **3 minutes** |
| 9.3-lock-it-down | hard / 75 | 9.2, 4.7, 8.1 | 9.2's end, plain HTTP, every pod reaches every pod, `/actuator` and `/chaos` are open to everybody | NetworkPolicies in `acme/infra`: default deny in both namespaces, then only the ways of the README's drawing. A CA in `~/ca`, HTTPS for `shop.test` with its certificate, the server's key encrypted in `acme/shop`; from outside only the page `/` itself and everything under `/api` |
| 9.4-wake-me-up | hard / 60 | 9.3, 7.6 | 9.3's end. `monitoring.tf` runs Prometheus and Alertmanager with almost empty configuration files; the pager runs on the VM | Scrape every shop pod; alerts "shop is gone" and "more than 5 % errors in the last 30 seconds", each true for 15 seconds first, with 7.6's group times; at the pager within 90 seconds, resolved within 90 seconds, nobody is woken when the shop is away for 10 seconds, or for a share of errors below 5 %; the network ways this needs, and no more |
| 9.5-rebuild-from-git (B) | boss / 90 | 9.1–9.4 | "The cluster is gone": a new, empty cluster. Left are both repositories, the state, last night's database backup, and on this VM what is never in Git: `~/.config/infra.env`, the age key, `~/ca`. Four joints are broken (below) | Bring everything back, from the backup too; make sure that next time Git is enough; write `~/runbook.md` |

All labs: VM `cap`. Setup 900 s, check 600 s as the hard limit (5 minutes when solved, D80).

**Quota of `shop`** (the spike's question d confirms it): `limits.memory` 2560 Mi, `requests.memory` 2560 Mi, 10 pods, no
Services of the types LoadBalancer and NodePort; defaults for a
container without values: limit 128 Mi, request 64 Mi. It has to hold 4 shop pods of 512 Mi for a moment (two, one more in a
rollout, one that is just ending), PostgreSQL (256 Mi) and two pods of a check (128 Mi together): 2432 Mi.

**How a check asks "from the shop".** It never starts a pod with the shop's labels: the Service would send customers to it.
`devlab_cap_probes` goes into the network of a real pod from the VM and asks from there, whatever the pod's image has in
it. It uses addresses, and asks the cluster's DNS server directly.

**A new pod is open for about a second** before the walls reach it (question c), so a probe from a pod of the check waits 4 s
after "Ready" and tries again before it says "open".

**"The internet" without internet.** The labs must work offline, so the check brings its own "outside": a network namespace
on the VM with the address 203.0.113.1 (reserved for documentation) and a small listener on 443. Not just an extra address of the VM:
there Docker's own listener already holds port 443 on every address. The second target is Gitea at
`172.28.0.1:3000`. At the same moment a pod without any policy (in `default`) must reach both, or the line fails with an INFO that
the test itself didn't work. The namespace goes away in the `trap`, and the next check removes a left-over one first.

### What each check verifies, and what must fail or pass
**9.1**
- Verifies: (1) from a **fresh clone** of `main` in an empty folder, `init -lockfile=readonly` works and `plan
  -detailed-exitcode` says 0; (2) the namespace `shop` has the same UID as in setup and `price-list` its random value
  (imported, not made again); (3) the state is in Gitea, and every stored version of it is encrypted (`encrypted_data`, no `resources`);
  it is the state that the code on `main` uses (lineage, serial and, if the address is another one, the encrypted text);
  (4) while the check holds the state's lock, a plan is refused, and the refusal names the check's own lock; (5) `deployer` can do
  all of the README's table in `shop` (SubjectAccessReviews), and nothing else in **any** namespace: the API server's complete list
  of its rights (SelfSubjectRulesReview, as `deployer`, for each namespace) minus the table and what every login may; the same
  list for every other ServiceAccount in `shop`; (6) by server dry run: a pod without limits gets them, one over the
  quota is refused, and so are a privileged pod and one with a `hostPath` (pod security counts for every user, so for `deployer`
  too); (7) **everything is in the code**: the namespaces, the quota, the LimitRange, the ServiceAccount, Role and
  RoleBinding are in the state (`tofu show -json`, by kind and name, so `kubernetes_manifest` counts too); then **drift**:
  the check changes the quota and deletes the LimitRange and the RoleBinding, `plan` says 2, `apply` from the clone brings
  all back; (8) neither the token nor the passphrase of `~/.config/infra.env` is in a commit (the user name `learner` may be), also not in a zip, which a saved plan is; and with a
  wrong passphrase the code can't open the state (else another one is written in the code).
- An empty plan (1) alone proves little: it is also empty for code that knows nothing of the quota. Hence (7). The
  ServiceAccount is only looked up, never deleted: its tokens would die with it.
- The change of the quota must not end in a conflict: `kubernetes_manifest` applies on the server's side and refuses
  fields that somebody else owns. `kubectl patch` conflicts even under the object's own manager's name (question b), because
  Kubernetes counts "Apply" and "Update" of one name as two owners. So the check looks into `managedFields`: if a manager
  made the quota with "Apply", the check changes it with `kubectl apply --server-side --field-manager=<that name>`; if not, with a
  plain patch. Both were repaired by `apply` without a conflict.
- Must fail: namespace deleted and made again (2); something made with `kubectl` and not in code (7); state in a local
  file (1, 3); `ignore_changes` on the quota (7); `cluster-admin`, `edit`, or `view` in the whole cluster, for `deployer` or
  `default` (5); one right more than the table: CronJobs, `deployments/scale`, `deletecollection`, `impersonate`, `bind`, a
  ConfigMap of `monitoring`, `/metrics` (5); a `lock_method` that Gitea doesn't know (4); a state at another address (3, 4); no pod-security label
  (6); code not pushed (1); a passphrase written into the code, or in a saved plan (8).
- Must pass: two Roles, one rule for all API groups, a RoleBinding for `deployer` as a `User`, `warn = restricted` next to
  `enforce`, a LimitRange with `min` or `max` that the shop fits in; one file or many, a module of their own, `for_each`, an `import` block or `tofu import`, variables with
  defaults, `kubernetes_manifest`, more resources than asked, `key_provider` in code or in `TF_ENCRYPTION`.
- Clean-up: quota, LimitRange and RoleBinding are saved on disk before the change and put back (`trap`, and the next check first); the
  check's lock has its own ID, and the next check removes a lock with that ID only.

**9.2**
- Verifies: newest `main` run green, two replicas with that commit's image, orders survive a new database
  pod; the password is in no commit, image or log, and the encrypted file opens for the pipeline's key and the
  teammate's. Then the check's own commits, one after the other (there is one runner): (a) a new page
  `/api/devlab-check/<random>` is live within 3 minutes and no request failed meanwhile; (c) an image with an old
  package: red, nothing new in the registry, the running version untouched; (d) a version that starts but never gets
  ready: red, **the old version answers all the time**, and the Deployment is back on the old image; (e) the pipeline's
  login is `deployer`, not an administrator. If (a) fails, (c) and (d) are skipped.
- **Cut for time:** (b), a commit with a failing test. 5.7 checks exactly that, setup gives the test job, and the
  tutorial shows it. A pipeline that ignores its tests therefore passes 9.2; the README asks for it, the check doesn't see it.
- **How (c) gets its hole.** An Alpine base under an Ubuntu-style Dockerfile wouldn't build, and the run would be red without
  any scan. So the check keeps the learner's Dockerfile and base and adds, at its **end** (an `apt-get upgrade` in it
  would undo it earlier), `USER 0` and one line that
  lowers the version of one installed package in the image's package list (`/var/lib/dpkg/status`; the README asks for an Ubuntu base, D75), as 8.5's
  third commit does. The package is `gpgv` (question g): on Ubuntu 22.04 and 24.04 its only HIGH is CVE-2025-68973, and it has no CRITICAL. First the
  check proves the finding: it puts that one line on top of the image that the learner's pipeline has pushed, and scans the result
  (it doesn't build the learner's Dockerfile itself: that needs the shop's jar). If that doesn't build or shows no such
  finding, the line fails with an INFO that says so, and nothing is pushed.
- Must fail: `rollout status || true` (d); a scan after the push, without `--exit-code`, or CRITICAL only (c); a
  tag `latest` with `imagePullPolicy: IfNotPresent` (a); applied by hand (a); `sops decrypt` into the log; `Recreate`
  (a, d); one replica (only the line "two replicas": Kubernetes' default rollout has no gap with one either); the
  admin's kubeconfig as the secret (e).
- Must pass: `rollout undo`, or applying the old commit again; one job or five; `kubectl set image` or a rendered
  manifest; a Dockerfile that builds in a stage, as long as the tests ran; a newer clean Ubuntu base image; Kustomize.
- Clean-up: `hello-repo.sh`'s machinery (D78): main goes back while the workflows are off, then the Deployment's pod
  template as it was saved (`DEVLAB_HELLO_PUT_BACK=template`), then the check's images. Until all is back, the state stays on disk.
- **What `hello-repo.sh` needs from this lab** (review of step 3): the settings are assigned after the **last** `source`, because sourcing
  it again puts the defaults back; the README fixes the names: Deployment `shop`, the shop as its **first** container, the
  full commit as the image's tag (after a killed check, the tag tells the check's version from the learner's).
- **The commit for (d) makes the app itself never ready** (for example a class that keeps its readiness at "refusing
  traffic"), and leaves the manifests alone. The spike changed the probe in `k8s/shop.yaml`; a pipeline that only runs
  `kubectl set image`, or keeps its manifests elsewhere, would go green with that, although it is valid. Not tried yet: it must
  not turn the shop's own tests red.

**9.3**
- Verifies: (1) from the check's own pods in `default` and in `shop` (without the shop's label): no answer from shop or
  PostgreSQL; the same for a listener the check starts in `monitoring`; that pod gets nowhere out either; (2) from the
  network of a real shop pod: PostgreSQL and DNS yes; the "outside" on 443, Gitea and the Kubernetes API no; (3) after
  new shop pods the shop is ready again;
  (4) `https://shop.test/api/products` with `--cacert ~/ca/ca.crt` only: 200, right name, at least 30 days left, signed by
  this CA and not the CA itself; (5) over plain HTTP no
  product comes back; (6) `/actuator/prometheus` and `/chaos`, also written as `//actuator` or `/api/../actuator`, not
  from outside (an Ingress path `/` of the type `Prefix` opens everything; it takes `Exact`); (7) the check deletes the policies, `tofu apply` from a fresh clone brings the same walls back; (8) the
  certificate's and the CA's private keys are in no commit or log in plain.
- Every "no answer" has a counterpart that must answer at the same moment, so a dead shop passes nothing. The check
  waits up to 30 s for a new policy to take effect.
- Must fail: ingress only (2); `0.0.0.0/0` for port 443 (2); policies made with `kubectl` (7); a self-signed certificate
  without the CA, or Traefik's default one (4); `podSelector: {}` as the allowed source (1); the policy without DNS (3);
  a rule for the whole VM instead of address and port (2); path `/` as `Prefix` (6).
- Must pass: a redirect or a 404 on HTTP; policies by pod label or by namespace name; one policy or ten; Ingress,
  IngressRoute or Gateway API if it works; RSA or ECDSA; YAML in the infra repository through `kubernetes_manifest`.
- Clean-up: pods by the check's label; policies saved before they are deleted, put back by `kubectl` if `apply` fails.

**9.4**
- Verifies: (1) Prometheus has every shop pod as a target, asked through the API server; after (4), the new pods too;
  (2) the rules with the `promtool` on the VM (the same version, D76) and made-up series, as in 7.6: the shop away for 10 seconds wakes nobody, and neither does a share of errors below 5 %;
  (3) **real errors**: the check switches on 50 % errors in one pod and sends requests: a page within 90 s, then "resolved"
  within 90 s after it stops; (4) **the shop scaled to 0**: a page within 90 s; (5) 9.3's walls still stand (a short version of its
  probes), and monitoring has **no more ways than it needs**: from the network of the Prometheus pod only the shop's port,
  DNS, Alertmanager, and from Alertmanager's only DNS and the pager's port; the "outside", Gitea (same address as the
  pager, other port), PostgreSQL and the Kubernetes API don't answer. The API server is allowed for Prometheus only if
  its configuration uses Kubernetes discovery; (6) plan says "No changes".
- (4) starts only after "resolved" of (3) has arrived: without pods the errors end too, and the error alert would resolve
  by itself, whatever the rules say.
- The trap worth knowing: when all pods are gone, the target is gone too, and `up == 0` never fires; it needs
  `absent(...)`. The tutorial shows `absent` on another example.
- Must fail: only `up == 0` (4); default deny taken away, or `monitoring` with every way out (5); `for: 10m` (3); `send_resolved: false` (3); an alert on
  the count, not the share (2); scraping through the Service, which sees one pod at a time (1).
- Must pass: other alert names, `job` labels, group times; `dns_sd` or Kubernetes discovery (needs its own small Role).
- Clean-up: two systemd timers, each set just before its step: errors off after 4 minutes, replicas back after 3, also when the check is
  killed (as `devlab_mon_chaos`); the errors are in one pod's memory only.

**9.5.** The four broken joints, each known from one of the labs before: (1) the state is still **locked** by a run
that died; (2) the state describes a cluster that no longer exists: the plan wants to make everything again, and that is right
here. The README advises against deleting the state, but the check judges the result: a new state is fine if it is in
Gitea, encrypted, and the plan is empty; (3) the pipeline's login is one of the old cluster; (4) the way Prometheus → shop had only been made by hand, so
after the rebuild everything looks green and **no error would ever ring** (corrected in step 9: "the shop is gone" does ring, falsely and all the time).
- Verifies: (1) the orders of the backup (random numbers from setup) over HTTPS; (2) plan "No changes" from a fresh
  clone, Git holds the way that was missing (all policies deleted and applied again, and then the walls are probed), and nothing in `shop` and
  `monitoring` is there that no code makes; (3) **end to end**: a commit of the check is live
  over HTTPS within 3 minutes; then errors → page, against that new version ("resolved" is 9.4's); (4) short versions of 9.2 (e) and 9.3 (1), (2),
  (5); (5) all secrets still encrypted; (6) `runbook.md` isn't empty (not graded, as 7.7).
- Must fail: walls taken away to get it running; the missing way, or a Service or Role, only by `kubectl`; an empty database; the
  administrator's login in the pipeline; a new local state.
- Not repeated here, to stay in the time: 9.2's (c) and (d), 9.4's scaling to 0.
- Must pass: the old state, or a new one in Gitea; `-refresh-only` first or a plain `apply`; the database restored before or
  after the shop starts; the old CA and certificate, or new ones in `~/ca`.
- Clean-up: as 9.2 and 9.4. Setup makes sure that no state of an older check is left (`devlab_cap_reset` does, through
  `devlab_ci_reset`): it would put a Deployment of the old cluster back.

### Hints and tutorials
Three hints each: where to look; which command shows the problem; nearly the whole answer without the values.
The READMEs of 9.3 and 9.5 start with "attack only your own lab machines" (D63): their probes go to pods in this VM only.

| Lab | Tutorial (in a namespace or folder of its own, with another example than the task) |
|---|---|
| 9.1 | Why code instead of commands; provider, resource, `init`, `plan` (reading `+ ~ - -/+`), `apply`; change something by hand and see **drift**; variables, outputs; the state: what is in it, why it is a secret, why it needs a lock; two terminals and a lock; `import`, and taking the `import` block out afterwards; `destroy`; the lock file; OpenTofu and Terraform; what is different in a real cloud. About 14 steps, 35 minutes |
| 9.2 | A pipeline as a chain of gates; `kubectl auth can-i`; a login with an end date; `rollout status` and its exit code; `rollout undo`, and why it doesn't undo a database change; scanning only the system packages |
| 9.3 | "No policy" means "everything is allowed"; the first default deny breaks DNS; one way at a time; testing from a throwaway pod; what a certificate promises; a CA in three `openssl` commands; TLS in an Ingress |
| 9.4 | Finding targets in a cluster; `absent`; share, not count; the way of an alert through three network rules; why nobody hears a broken alarm |
| 9.5 | Short: order of a rebuild; what is not in Git (keys, data, backups); a stale lock; reading a plan against an empty cluster; a runbook |

## Files
- create: `labs/09-capstone/9.1-platform-as-code/` … `9.5-rebuild-from-git/` (no `module.yaml`: the title is in `course.yaml`)
- create: `vms/cap.yaml`, `vms/cap-cloud-init.yaml`
- create: `vm-lib/tofu.sh` — OpenTofu, provider mirror, `tofu.rc`, self-test; its own file, so Module 6 can use it
- create: `vm-lib/capstone.sh` — provision and reset of `cap`; the end state of each lab (`devlab_cap_with_infra`,
  `…_pipeline`, `…_walls`, `…_alerts`); check helpers
- change: `vm-lib/hello-repo.sh` (settings, D78), `vm-lib/k8s.sh` (`DEVLAB_K8S_HTTPS`; `DEVLAB_K8S_GATEWAY`, `DEVLAB_K8S_JAVA`), `vm-lib/gitea.sh` (Go only where
  wanted), `vm-lib/sec.sh` (Maven cache with tests, if asked for), `vm-lib/mon.sh` (the pager's address); each default
  is today's behaviour
- change: `labs/course.yaml` (`id: 9`, `dir: 09-capstone`, `{ en: "Capstone", uz: "Yakuniy loyiha" }`; in step 5),
  `.github/scripts/labs-e2e-modules.py` (already in step 2: owner 9 for `vms/cap*.yaml`, `tofu.sh`, `capstone.sh`, and
  added to every owned helper they use: `k8s.sh`, `guard.sh`, `gitea.sh`, `hello-repo.sh`, `sectools.sh`, `sec.sh`, `mon.sh`)
- change: `README.md`, `docs/releases/v0.8.0.md`, `project.md`
- only if D80 asks for it: `MultipassProvider.java`, `JobController.java`, `LabCycleVmTest.java`

## Steps (one PR each, in order)
1. **project.md and this plan** (architect). *Done when:* the docs PR is merged.
2. **Spike: `cap`** (lab-author; security-reviewer for the downloads). `vms/cap*.yaml`, `tofu.sh`, `capstone.sh`
   (provision, reset), the settings in `k8s.sh`, `gitea.sh`, `sec.sh`, `mon.sh`, and the owners in
   `labs-e2e-modules.py`: a `capstone.sh` without an owner that uses `gitea.sh` fails that script's self-test. Module 9 has no
   lab until step 5, so **CI doesn't test `cap` in steps 2 to 4**; it is only tested locally, and the PRs say so. (The
   changed shared helpers do run the jobs of their other modules.) Results are written into this plan, below the table.

   | | Question | Stop, or fallback |
   |---|---|---|
   | a | Gitea 28.4.0's state registry: save, read, lock, refuse a second lock, `force-unlock`, with encrypted state; a login that may do only this | doesn't work → `kubernetes` backend in `default` (D72) |
   | b | `tofu init/plan/apply` with the VM's internet cut; does `tofu` try to connect anywhere (`strace`)? Is the lock file from the mirror accepted with `-lockfile=readonly`? Can the passphrase be a variable (`TF_VAR_state_passphrase`)? A field of a `kubernetes_manifest` object changed by `kubectl patch` with its own field manager: does `plan` see it and `apply` repair it without a conflict? An `import` block left in the code: does `apply` still work on an empty cluster, as in 9.5 (OpenTofu's page doesn't say)? | tries to go out → block it for the `tofu` commands (no proxy, no DNS name of a registry) and write down what it asked for; if it then doesn't work: only the `kubernetes` provider unpacked by hand (`-plugin-dir`). Conflict → 9.1's check deletes the quota instead. Import block fails → the reference code has none left, and 9.1's README says to take it out |
   | c | Do NetworkPolicies work in this one-node k3d cluster, both directions, also pod to pod on the same node? Also from a pod to the API server (by its Service address and by the node's) and to the VM's gateway `172.28.0.1`, by port? How long until a new one counts? Do probes and Traefik still get through? Does the check's "outside" work (a network namespace with 203.0.113.1:443: reached from a pod without policies, not from one with them)? | not enforced → another policy controller for k3s, pinned; if that fails too, 9.3 is put off, the other labs go on without its walls, and it is written down for the owner. Only the API server or the gateway not filtered → those probes go, and the README says what the walls don't cover |
   | d | Memory: everything of the budget at once, sampled every second for one pipeline and one rollout. Is the quota of `shop` wide enough for that? | below 400 MB available, or any OOM kill → one replica plus a surge; still too little → 5 GB and a note for 8 GB computers |
   | e | First boot: seconds and bytes on `cap`; disk | over 20 min → pull Trivy's database and the images at the same time as the Maven build; then D80 (a) |
   | f | Shop with tests: offline as `gitea-runner`, time and memory; `docker build` offline from the Temurin image in Docker; push → live (budget 90 s); a version that never gets ready: red and back (budget 110 s) | live over 2 min → `-DskipTests` in the image job, tests once |
   | g | Trivy `--pkg-types os` on the shop image, offline: no Java database wanted? Is `eclipse-temurin:21-jre-noble` free of fixable HIGH/CRITICAL in the pinned database? Which installed package, set to an older version in `/var/lib/dpkg/status`, gives a fixable HIGH and no fixable CRITICAL (Ubuntu's own ratings count, and it gives HIGH rarely)? Does the image still build with that line? | findings in the base → a newer pin or its Alpine variant. No such package → an old `21-jre-noble` image by digest (~100 MB more), the best one found by scanning, CRITICAL accepted if there is no other; 9.2 then can't tell a CRITICAL-only gate, and 8.5 stays the place for it |
   | h | Pods → the pager on `172.28.0.1:9095`: is it there after a reboot (Docker first), and can't the computer or another VM reach it? Page and "resolved" times (budget 45 s each) | over 90 s → shorter windows in the task |
   | i | Port 443 through k3d; the cluster made again takes how long; does a `kubectl create token` of 30 days live 30 days? | — |
   | j | A test check that sleeps 5 and 8 minutes, started in Chrome, Edge and Firefox and with the CLI: does the answer arrive? | not after 8 → waits cut to what arrives; not after 5 → 9.2 loses (c), 9.5 its errors part, 9.4 its scaling to 0 (`promtool` tests that rule), and 4.6 has the same problem today: written down as a bug; a check as a Job only as a written proposal |
   | k | The arm64 images of Prometheus and Alertmanager exist under the pinned digests (that `mirror.gcr.io` serves both digests, and the SHA-256 of OpenTofu and the provider, were checked in the review of this plan) | — |
   | l | Restart of the VM, restore of `clean`, a reset on a used VM: all back, also with a new address; guard 200/403 | — |

   **Results** (2026-12-23, Windows 11, HCS, VMs `spike-cap` and `spike-cap2`, 4 CPU / 4 GB / 25 GB, cloud-init merged as devlab
   does; scripts as root over SSH; a throwaway `acme/infra` and `acme/shop`, not the labs' own code):

   | Question | Result |
   |---|---|
   | (a) state registry | Works. OpenTofu 1.13.13: `init` 0.9 s, `apply` 1.5 s. The stored state has `encrypted_data` and no readable resource name; wrong passphrase: "decryption failed". A second lock: 423, and `plan` ends with 1 and shows who holds it; `force-unlock -force <ID>` works, also after `kill -9` of an `apply`. Older versions can be read by number. An account in a team with only packages, token `write:package`: state and lock yes; user, repository and organization API 403. **But** it can push container images to `acme` too: Gitea has no narrower scope. **In a public organization anybody can read the (encrypted) state without a login** (locking and writing: 401); in a private one reading is 401 too |
   | (b) offline, drift, import | With the internet cut, `init`, `plan`, `apply` work; `strace` shows connections only to Gitea and the API server. Another provider fails at once and names the mirror; a registry *module* tries registry.opentofu.org and fails after 10 s. `-lockfile=readonly` accepts the lock file; `init` writes `h1:` only for its own CPU, so setup's copy holds both. `TF_VAR_state_passphrase` works. **`kubectl patch --field-manager=<the object's own>` does conflict** for `kubernetes_manifest` (Apply and Update count as two owners); `kubectl apply --server-side --field-manager=<that name>` doesn't: `plan` 2, `apply` ok, `plan` 0, and a plain patch is repaired for the typed resource. An `import` block left in works with the old state, but with an **empty state and no namespace** `apply` fails |
   | (c) walls | Enforced both ways, also pod to pod on the one node. Without policies, a probe reached the shop, PostgreSQL, the API server (Service and node address), Gitea, the pager and 203.0.113.1:443; with default-deny in `shop` and `monitoring`, the shop pod reached only PostgreSQL and DNS, and a pod in `default` still reached Gitea and "outside" (the control). A rule for the gateway's port 9095 opened the pager and not Gitea on the same address. Traefik kept answering 200, new shop pods behind the walls were ready in 14 s. **A fresh pod could still reach outside for about 1 s.** `nc` of Alpine's busybox: 0 for open, 1 for closed |
   | (d) memory | Shop (2), PostgreSQL, Prometheus, Alertmanager and one pipeline with rollout, sampled every second: lowest 1163 and 1043 MB available, no OOM kill. The quota is wide enough (1280 of 2560 Mi of limits used after the rollout; its peak was not read) |
   | (e) first boot | `multipass launch` 591, 716 and 1056 s; 1.96, 1.81 and 1.81 GB received; disk 8.0, 7.8 and 7.8 GB (the first from this step's first files). The third did the same as the second, only slower (the cause was not looked into; most of the steps are downloads). Of the 716 s: Gitea and cluster 269 s, images 48 s, Java and Maven 25 s, Maven files 186 s, OpenTofu 12 s, Module 8's tools 124 s, the rest boot and base packages. Not over 20 minutes, so nothing in parallel and no longer launch limit; the third is close, so step 5 looks at CI's time too |
   | (f) pipeline | Offline: `mvn verify` with tests 13–14 s (Spring context, no database), package 3 s, `docker build` 3–4 s, scan 3–4 s, push 1 s, rollout 13–18 s. Push → live **40 s**; with a VM that can't resolve its own name 81 s, because each checkout waited 20 s, so `cap` is in `/etc/hosts`. A version that never gets ready: red and back on the old image after 92 s; old package: red after 69 s (with those waits) and 31 s, nothing in the registry. In the four runs where a loop asked the shop all the time (268 to 837 requests), every answer was 200 |
   | (g) scan | `--pkg-types os`: 3–4 s, no Java database wanted (without it, the scan stops). HIGH with a fix, no CRITICAL, in the pinned database: D28's noble pin 5, newest noble 2, resolute 6, alpine 16, **jammy 0** → base image is jammy (D75). `gpgv` set to an older version: 1 HIGH, 0 CRITICAL, and the image still builds; the pipeline's scan stopped it. No old image needed |
   | (h) pager | Pods reach `172.28.0.1:9095`; after a restart of the VM it runs, with no failed start. Not reachable: from the computer; from another network with a route to it (there Gitea answered 200, and without systemd's filter the pager answered too, so the filter is what stops it); nor from the VM itself. "Too many errors": page 30 s, resolved 30 s, twice; "shop is gone": page 30 s, resolved 20 s |
   | pod security | `baseline` on `shop`: shop and PostgreSQL run without a warning; a privileged pod, `hostPath` and `hostNetwork` are refused. `deployer` can still *create* a Deployment with such a pod (only a warning), but no pod starts, and it can't create pods directly: **9.1's check does its dry run with a Pod, as administrator**; a Deployment would prove nothing. `restricted`: PostgreSQL 17-alpine as user 70 doesn't start on a fresh local-path volume, whose folder belongs to root ("could not change permissions"); the shop itself was not tried with a working database there. So `baseline` stays |
   | (i) cluster, HTTPS, token | A new cluster with its network 62 s. HTTPS on port 443 with an own CA works (`curl` without the CA: exit 60); Ingress for `/` (Exact) and `/api` only: `/actuator` and `/chaos` 404, also with `//`, `..`, `%2e%2e` and `..;`. Port 80 still answers 200 until the learner closes it. The API server gives a token of 720 h exactly 30 days, and also 730 days |
   | (j) long requests | A local test server, answers after 4, 5, 6 and 8 minutes: arrived in Chrome and Edge (headless, devlab's own htmx) and `curl`; Java's `HttpClient` with the CLI's settings 5 and 8 minutes. **Not tested:** Firefox (not installed), devlab's own Tomcat |
   | (k) arm64 | Both indexes list arm64, and `mirror.gcr.io` serves both under the pinned digests (97 and 40 MB). Not run on an arm64 computer |
   | (l) restart, `clean`, reset | After a restart: cluster ready in 23 s, shop, Gitea, runner and pager back. After restoring `clean`: 19–29 s, new address, guard 200 and 403. Reset: 9 s (internet cut) and 17 s on `clean`, 66–72 s on a used VM (67 s with the internet cut) |
   | shared helpers | With the default settings, old and new `k8s.sh`, `gitea.sh`, `sec.sh` and `mon.sh` issue the same commands and write the same files (a trace with stubs in the VM). Not run: the labs of Modules 4, 5, 7 and 8; their CI jobs run for the PR |
   | OpenTofu's signature | cosign 3.1.7 in the VM: "Verified OK" for the v1.13 identity, refused for `refs/heads/main`. For the provider only its SHA-256 was compared (its GPG signature was not checked) |

   Changes against the plan (on the owner's behalf 2026-12-23, for review): (1) **base image jammy**, not noble (D75);
   (2) the gateway needs a setting to be `172.28.0.1` (D76); (3) 9.1's check changes a server-side applied quota with
   `kubectl apply --server-side` (below, 9.1); (4) the package for 9.2 (c) is `gpgv`; (5) `cap` and `shop.test` are in
   `/etc/hosts`; (6) **the reference code has no `import` block left**, and 9.1's README says to take it out after the import,
   because 9.5 starts with an empty cluster; (7) `acme` stays public, although everybody who reaches Gitea can then
   download the encrypted state: the passphrase is long and random, and a private organization would need a login for the cluster's
   image pulls too (not tried). 9.1's README says so, and that a real team would make it private; (8) 9.1 (6) uses a Pod,
   not a Deployment; (9) the clock of a new VM can jump during the first boot, so
   `capstone.sh` counts seconds with `/proc/uptime`; the waits in the older helpers use `SECONDS` and have the same weakness.

3. **`hello-repo.sh` with settings** (lab-author; security-reviewer looks at the clean-up; code-reviewer). No change for
   `acme/hello`. *Done when:* Module 5 and Module 8 jobs are green, and their killed-check tests were repeated on 5.7 and 8.7.

   **Settings** (assigned after `source`, before any function is called; nothing is computed from them while sourcing, so
   `capstone.sh` can source the file first and set them in its own block):

   | Setting | Default | For the Capstone |
   |---|---|---|
   | `DEVLAB_HELLO` | `acme/hello` | `acme/shop` |
   | `DEVLAB_HELLO_FIRST_COMMIT` | `The greeting app` | the message of `acme/shop`'s first commit |
   | `DEVLAB_HELLO_NAMESPACES` | `(staging production)` | `(shop)` |
   | `DEVLAB_HELLO_PUT_BACK` | `image` | `template` |

   Decided here (on the owner's behalf 2026-12-23, for review):
   - **The repository's name is the only name.** Image and package, Deployment and its container, the clones and the state of
     a killed check (`/var/lib/devlab/check-<name>`) follow from it. Settings of their own could be forgotten, and then a check
     would delete another repository's images or put nothing back. So the Deployment of 9.2 has to be called `shop`.
   - **No setting for workflows:** the restore switches off all that are on, and on again; which run a check
     waits for is already an argument of `devlab_hello_run`. Organization `acme`, account `learner` and the lock (one check at a time
     on the VM, for all repositories) stay fixed.
   - **`template`** puts the whole pod template back, not only the image: the pipeline of 9.2 applies manifests, and the
     spike's "never ready" commit changes the readiness probe, which would stay in the cluster after a kill. Not put back:
     replicas, Services, Secrets and what else a manifest holds; a lab that changes them saves them itself, as 8.7 does.
   - **It also puts back who owns the template's fields** (`managedFields`), in a second request. Otherwise the next `kubectl apply
     --server-side` of the learner's pipeline ends in a conflict with `kubectl-patch`, or with the pipeline's own `rollout undo` of the
     check's commit. With `image`, `kubectl set image` still becomes the owner, as before.
   - **After a killed check, only what is certainly the check's goes back:** an image whose tag has the check's commit in it (7 characters
     or more), or the same digest as one of its images. If the old image is back but the template differs (a pipeline that answers a failed
     rollout with `kubectl set image`), the Deployment's ReplicaSets tell: the template is the check's if it equals that of a
     ReplicaSet with a check's image, but for the image. Everything else stays, with an INFO if the image is the old one. In the
     registry, too, only the check's versions go.
   - **The state is deleted only when the cluster has done it.** No answer: tried for about ten seconds, then the state stays for the next check.
     "Not found" or "invalid" (Deployment deleted, or made again with another selector): an INFO, and the clean-up goes on, or no check
     could ever run again. If the cluster doesn't answer before the check's first push, nothing is pushed.
   - **Limits after a kill:** a hand-made change on top of the check's *own* image goes back with it; the check's template stays if
     somebody changed it further or no ReplicaSet remembers it (`revisionHistoryLimit: 0`), and so does an image that was pushed only under
     a tag without the commit; a push cut off in the middle can leave parts without a tag in the registry.
   - **`devlab_hello_publish` works for a second repository:** it makes the organization only if it isn't there.
   - `devlab_ci_reset` removes the state of every repository. A check cleans up only its own repository's.
   - The restore runs as root and touches nothing in the learner's folders, so no link there can lead it astray.

   **Results** (2026-12-23, VM `spike-ci`, seconds; every cycle: setup, check fails, solve, check passes, solve again, check
   passes):

   | Lab | setup | check at the start | solve | check, solved, twice |
   |---|---|---|---|---|
   | 5.2 | 15 | 16 | 0 | 27, 25 |
   | 5.4 | 28 | 3 | 18 | 34, 36 |
   | 5.5 | 33 | 0 | 25 | 12, 12 |
   | 5.7 | 18 | 17 | 36 | 28, 26 |
   | 8.5 | 39 | 28 | 1 | 38, 33 |
   | 8.6 | 27 | 21 | 8 | 33, 27 |
   | 8.7 | 42 | 2 | 0 | 39, 25 |

   Checks killed with `kill -KILL` while `main` held their commit; "next check" is the whole check after it, with the repair:

   | Killed | 5.7: after, next check | 8.7: after, next check |
   |---|---|---|
   | right after the push | 3, passes in 35 | 3, passes in 32 |
   | production runs the check's image | 12, passes in 40 | 10, passes in 30 |
   | 5.7: second commit on `main`; 8.7: its run is over | 15, passes in 32 | 14, passes in 28 |
   | in the clean-up, workflows switched off | 21, passes in 36 | 16, passes in 29 |
   | right after the push, then the learner pulls, commits and pushes | 3, passes in 27 | 3, passes in 24 |

   After the first four, `main`, the pod templates, the registry (with its numbers), 8.7's Secret, branches and workflows were
   as before, and no state was left. In the last, the learner's commit stayed on `main` and in production, and an INFO named the check's
   commit to revert.

   **Old against new code:** publish, environments, push, pull request and take-back with both versions, every
   call of `kubectl`, `docker`, `curl`, `git` and `sudo` written down: the same, but for one question more (does the organization
   exist?) and the repository's name as an argument of the learner's shell.

   **`acme/shop`** next to `acme/hello`, with real runs (hello's Go app under the name `shop`, a manifest applied by the pipeline, a moving
   tag `newest`, `rollout undo`): with `image` and with `template`, not killed, killed after the push, when live and in the clean-up, and with
   the learner's commit on top; with `template` also killed with the never-ready commit on `main` and with its probe in the
   cluster. The next check always passed (14 to 28 s with `image`, 52 to 64 s with `template`, which has one commit more), and `main`, image, registry,
   branches and workflows were as before; the whole pod template only with `template` (an annotation with the commit stays otherwise).
   `acme/hello` didn't change meanwhile, nor did the state of a killed 5.7 check that waited on the disk; 5.7's next check then
   repaired it.

   **After the reviews** (same day and VM; `acme/shop` as above, `template`). The tables above are from before these
   changes; again with them, one cycle each: 5.4 (solved check 30 and 37 s), 5.7 (26 and 21 s), 8.7 (36 and 25 s), and the first four kills on
   5.7 (next check 30 to 37 s) and 8.7 (31 to 35 s): all passed, everything as before. The proof with `acme/shop` in `image` mode and the
   comparison of old and new calls were not repeated.

   | Case | Result |
   |---|---|
   | Killed with the never-ready commit; the pipeline ends with `kubectl set image`; then the next check | old image with the check's probe before; template, owners, main and registry back. The code before the reviews left the probe and deleted the state |
   | The same with the check's good commit live before it | all back |
   | The learner then changes the Deployment by hand (`kubectl set env`), after `set image` and after `rollout undo` | the change stays, with an INFO |
   | Patch refused twice ("connection refused", simulated) | all back in the same check |
   | Patch always refused (simulated); API server paused for 75 s | that check fails after 13 and 75 s, state and images are kept; the next one puts all back |
   | API server paused for 15 s | all back after 19 s |
   | Deployment deleted; made again with another selector | INFO, main is back, no state left |
   | Pipeline with `kubectl apply --server-side`, going back by `rollout undo` or by `set image`: check, check, killed check, repair, push of the learner | all green, owners as before. With the code before the reviews the second check failed |
   | The learner deploys an image of their own (tag `mine`) after the kill | it goes on running and can be pulled; the check's image is gone |
   | The check's image deployed by digest | recognised, all back |
   | An image name with a line break | no commit is sent, INFO, no state left |

   Kinds of apply tested: `kubectl apply` (client side) and `kubectl apply --server-side`, both with one manager. Not tested: `apply -k`,
   `replace`, `--force-conflicts`, Helm.

   **Not tested:** the real shop and the VM `cap` (steps 5 and 6); two replicas that need longer than 60 s to come back (the restore
   then goes on, as today); 5.6 and 8.1 to 8.4 and 8.8, which don't push through this code; CI.
   (5.1 and 5.3, which publish through it, passed one cycle each. 5.1's second solve ends with an error, with the old code too.)
4. **Pager, chaos and policy probes for checks** in `capstone.sh` (lab-author), with a killed-check test for each.

   **Results** (2026-12-23, VM `spike-cap`, the spike's shop behind walls, Prometheus and Alertmanager in the cluster):

   | What | Result |
   |---|---|
   | errors → page → resolved | 29 to 38 s and 20 to 31 s, four rounds (D80: 45 each) |
   | shop at 0 → page, back up | 34 and 40 s (D80: 40, so no room; the limit stays 90), 12 and 13 s until ready |
   | probes | 13 at once: 1 s, 3 to 4 s when something doesn't answer, 4 to 5 s with new pods; new walls hold after 6 to 7 s (D80: 40) |
   | nobody takes it back | errors gone after 245 and 247 s, replicas back after 181 and 182 s |
   | killed check | 37 cases: `KILL` for the group and for the script only, `TERM`, and at 19 moments while a helper switches on or takes back. The next check starts at once, takes 0 to 5 s for the repair, and all is as before, also the owner of `replicas` |
   | walls with a mistake | `0.0.0.0/0` for 443, `podSelector: {}`: seen. PostgreSQL gone, no "outside", no such pod, a port without a listener: unknown. No cluster: 2 |
   | the learner's rules | the check's pod starts under `restricted` and a LimitRange with `min` and `max`; over the quota it is refused, with the reason |
   | pager of 7.6 | its routes and its own four conditions, with Alertmanager in the cluster: pass |
   | 9.1 | full cycle with the new files: setup 74 s on a used VM, start 7 lines fail, solve 5 to 7 s, check 18 to 26 s; check killed in 20 ways, only its `tofu` in 9: the next check passes each time |

   Faults that the tests found: (1) `devlab_cap_reset` ended every setup without a word when there was no "outside" to remove
   (`set -e`); (2) a probe pod behind a default deny can't see that a target lets everybody in: hence `devlab_cap_free_out`; (3) with
   `k8s.sh` sourced again after `capstone.sh`, the address of Gitea and the pager is empty: the probes now stop and say so.

   | Helper | What it does | For |
   |---|---|---|
   | `devlab_cap_check_back` | takes back everything below; at the start of a check and in its `trap` | 9.3, 9.4, 9.5 |
   | `devlab_cap_now`, `_pages`, `_page_wait`, `_quiet` | alerts that began after a moment: rang, over, still open; waits for one; waits until the alerts of an earlier fault are over | 9.4 (3), (4); 9.5 (3) |
   | `devlab_cap_errors_on`, `_errors_off`, `_requests` | errors in one shop pod, 4 minutes at most; customers' requests, 7 minutes at most | 9.4 (3), 9.5 (3) |
   | `devlab_cap_shop_away`, `_shop_back` | the shop at 0 replicas, 3 minutes at most, and back | 9.4 (4) |
   | `devlab_cap_outside`, `_probe_pod`, `_free_out`, `_probes` | the "outside", the check's own pods, a free way out for some of them, and a list of probes at the same moment: open, blocked or unknown | 9.3 (1), (2), (7); 9.4 (5); 9.5 (2), (4) |

   Decided here (on the owner's behalf 2026-12-23, for review):
   - **A page counts by the time its alert began**, not by the time of the message: Alertmanager repeats old alerts. So the pager now
     stores `startsAt` too (one more field in `mon.sh`; Module 7 doesn't read it).
   - **An alert that is still open makes no new page.** After a killed check, the next one waits for its end (`devlab_cap_quiet`), once.
   - `devlab_mon_chaos` isn't reused: it is made for one shop on the VM's port 8080. Only its way with the timer is the same.
   - The note on disk names the pod **and its container**: after a restart the errors are gone, and the check has nothing to take back.
     A shop without `/chaos` is an answer of its own, and doesn't block the next check.
   - Scaling back gives the field `replicas` to its owner again, as `devlab_hello_owners_back` does for the pod template. A
     number that somebody else has set meanwhile stays.
   - **Every probe's counterpart is the node itself**, at the same moment to the same address: NetworkPolicies don't stop it. If the node gets
     no answer either, the result is "unknown", not "blocked". All probes of a list run at once, from the network of the pod.
   - A pod's walls get 4 seconds, not 3: Kubernetes gives the start only in whole seconds.
   - If a result is not as expected, all probes are tried again until the time is over; then it must hold twice in a row.
   - The check's pods bring **no values for memory**, as the dry runs of 9.1: the learner's LimitRange gives them. They fit under
     `restricted`, and are never "ready", so a pod with the shop's label gets no customers. With 9.1's `dry_pod` they share only
     the reason of a refusal (`devlab_cap_refusal`): one is a dry run with a spec to be refused, the other a real pod.

   For 9.3 (1): `podSelector: {}` as the allowed source shows only from a pod in `shop` with the label `dev.devlab/free=1`, after
   `devlab_cap_free_out shop`. For 9.4 and 9.5: call `devlab_cap_quiet` before each fault, or an old alert's page may come in between.

   After the review of PR 107 (written in 9.3's branch, and tried in the VM on 2026-12-24 with 9.3's walls standing: every point below did what it says):
   - Only messages to the pager's address `/page` count; a ticket wakes nobody. An error inside the reader is "can't be read", not "none".
   - A half-built "outside" is taken down again, and the probe asks first whether the way to it is there: it never leaves the VM.
   - A probe that can't enter a pod's network is "unknown"; before, some of these errors counted as "blocked".
   - The extra policies of `devlab_cap_free_out` (one or several namespaces) end by themselves after 10 minutes. All timers try up to six times.
   - `devlab_cap_pod` tells "no answer" (1) from "no ready pod" (2).
   - **The timers don't survive a restart of the VM.** Errors end with the restart anyway; a shop at 0 replicas stays there
     until the next check, whose first step brings it back.
   - `kubectl get --raw` follows a redirect that the learner's pod answers, to any address and as root: a pod that somebody has broken into
     could send data out of the VM that way. `kubectl create --raw` (a POST) does it too, after 301, 302 and 303 (corrected 2026-12-27: this
     plan said that it doesn't). So the checks ask pods only with `devlab_cap_ask` (since 9.4; 9.3 too), which never follows, for a GET and a POST.

   For the authors of 9.4 and 9.5:
   - 9.4's README names the address `http://172.28.0.1:9095/page`, because the check counts nothing else, and says: after a restart of the VM in the
     middle of a check, click Check again.
   - `devlab_cap_quiet` sees only alerts that have reached the pager. So 9.4 (4) looks at the name of what rang and at (3)'s
     alert: a late error alert is no "shop is gone".
   - No probe pod with the shop's label while the check waits for a page: Prometheus may take it for a shop that is down.
   - 9.5 pushes commits too: it passes `devlab_hello_check_trap` a cleanup of its own that calls both `devlab_hello_check_cleanup` and
     `devlab_cap_check_back`.

   **Not tested:** HTTPS with the learner's own certificate (9.3), the helpers inside a real check of 9.3 to 9.5 and their whole time, Prometheus
   with Kubernetes discovery, Module 7's own VM with the changed pager, restart of the VM in the middle of a fault, arm64, CI.
5. **Lab 9.1** + `course.yaml`. From here on CI has a Module 9 job.

   **Results** (2026-12-23, VM `spike-cap`, Windows 11, HCS; scripts as root over SSH, the learner's part as `learner`):

   | What | Result |
   |---|---|
   | setup | 11 to 21 s on `clean`, also with the internet cut, 67 to 83 s on a used VM (new cluster) |
   | check | solved 16 to 24 s (budget 70), at the start 3 s; right after a restart of the VM 40 s, with the wait for the cluster, also when the VM was cut off in the middle of a check. At worst: Gitea stopped 60 s, cluster stopped 142 s (budget 150), each with one line that says so |
   | solve | 5 to 6 s |
   | full cycle, internet cut | start: 7 lines fail, 2 are "not tested yet"; solved: 12 of 12, twice; setup on the solved VM: fails again |
   | tutorial | all 45 `run` commands in one terminal of `learner` after a fresh setup; afterwards the task is untouched (first round; since then only text was added) |
   | hint 3 | followed by a script, with the numbers of the README: passes |
   | must fail | namespace made again, `kubectl` only, `ignore_changes`, `cluster-admin`, no pod-security label, code not pushed, passphrase or token in a commit (also an old one): 1 line each; local state 2; `edit` 2 (it also lacks Traefik's kinds) |
   | also tried | another passphrase only in the code, open first versions of the state (pass again once deleted), no `lock_address`, a lock left by a killed `apply`, wrong numbers, rights for the ServiceAccount `default`, a second RoleBinding by hand, another provider version, a variable without a value, a wrong token: each fails, with its reason |
   | must pass | a module of their own with `for_each`, an `import` block and defaults; `tofu import`; `kubernetes_manifest` with other names, more resources and the block still there (an INFO says so); `TF_ENCRYPTION`; a ClusterRole bound in `shop`; `acme` private; `2.5Gi`; the user name in the code |
   | after the review of PR 105 | 20 cases of too many rights: 1 line each, with the kind and the namespace; two Roles, one rule for all groups, a `User` as the subject, `warn = restricted`, `min`, `max`, `memory` as the quota's name pass; `lock_method` that Gitea doesn't know 1, state copied to another address 2, `backend "local"` with an old state in Gitea 2, saved plan 1 (also only in the history). Applied before the encryption: hint 2's way out works |
   | half-broken VM | setup with Gitea stopped, Docker stopped (now started again), cluster deleted, state locked, check killed in the middle, folder in the place of `infra.env`, no `.bashrc`: a good start each time, 67 to 72 s |
   | only `tofu` killed | at each of the check's runs: a line with a true reason, the next check passes |
   | killed (`kill -KILL`) | with the lock, with the quota changed, with the objects deleted, during `apply` (whole group, and only the script): the next check passes, objects and `main` as before. When the learner has renamed the objects since, his stay. SIGTERM: all back at once |
   | Traefik | `deployer` can publish `api@internal` (200), and a LoadBalancer gets a port of the node: hence the two zeros in the quota (D74) |

   Decisions (on the owner's behalf 2026-12-23, for review):
   - The check holds the state's lock while it works, and runs its own `tofu` with `-lock=false`: a killed check leaves only
     a lock with a known ID. For its one `apply` it gives the lock back, because Gitea takes no new version while it is
     locked. So for about two seconds a run of the learner's could write too; the README asks not to run `tofu` meanwhile.
   - Names of the Role, the quota and so on are free; only `shop`, `monitoring`, `deployer` and the state's address are fixed.
     Everything of these kinds in `shop` has to be in the code, except Kubernetes' ready-made ClusterRoles.
   - Steps that need an earlier one print "Not tested yet" (INFO), not FAIL (D80).
   - An `import` block left in the code is an INFO, not a FAIL: it works today, and the README asks to take it out.
   - `solve.sh` uses the reference code of `capstone.sh`, so the check also tests what 9.2 to 9.5 start from.
   - Traefik's own API stays reachable for `deployer`: it is read-only, and closing it means changing `k8s.sh` for this VM; 9.3 looks at it.
   - Each check adds one version of the state in Gitea, with the same content. With about 100 versions, it takes 22 s.
   - The review of PR 105 (two reviewers, one tester) changed the check: `deployer`'s rights are the API server's complete list, not
     samples; the refused plan must name the check's own lock; the state must be the one of the code; saved plans count as commits
     of the passphrase; dry runs use values that a LimitRange with `min` or `max` allows, and the reason comes from the API's
     answer; the learner's commands don't inherit the check's lock file, and what a killed one leaves is stopped (seen: a provider
     lives on after its `tofu` is killed); saved objects are thrown away only when the API says that the namespace is another one.
   - A right to a kind that this cluster doesn't have is not counted: with one rule for all API groups, there are many. Counted is every
     verb the table doesn't name, so also `*` on a kind of the table. Reading `pods` in `metrics.k8s.io` and `events` in
     `events.k8s.io` is allowed, because the table says only "Pods" and "Events".
   - `deployer`'s rights through a group fail in the drift line, with their own INFO: then every pod in `shop` has them.
     An unencrypted `fallback` left in the code, or a state file on `main`, is an INFO.
   - Accepted gaps: a quota whose `scopes` leave out pods with a deadline (`NotTerminating`); a token or passphrase in base64, or in an
     archive that is no zip; a ServiceAccount of another namespace with rights in `shop`.

   Not tested: arm64; the lab in devlab's own pages and with the CLI; the whole `labs-e2e` job. The changes for the review of
   step 2 were tested by resets of a used VM, not by a new first boot (only the reset, the messages and the order in
   `devlab_tofu_install` changed).
6. **Lab 9.2** (security-reviewer: the login, the secrets).

   **Results** (2026-12-23 and 24, VM `spike-cap`, Windows 11, HCS; scripts as root, the learner's part as `learner`; each version was
   compared with the repository by checksum). "Final" is the last version of the check; the other cases ran on the versions
   before it, and the changes since then don't touch what they test.

   | What | Result |
   |---|---|
   | setup | 41 to 46 s on `clean`, 87 to 99 s on a used VM (new cluster) |
   | check | solved 223 to 252 s when nothing else happens (budget 285), at the start 2 to 3 s. The last runs on the final version took 236 to 321 s (the reason was not measured; the computer was short of memory, and some of them first made room on the disk), and 274 to 315 s when it first cleans up after a killed one. So the 5 minutes of D80 hold for a normal run, with these exceptions; answers after 8 minutes arrived in the spike, and the limit in `lab.yaml` is 600 s |
   | parts of a solved check | state of things and answers 4 s, new database pod with the search in the image and (c)'s proof 25 to 35 s, (a) 53 to 61 s, (c) 27 to 34 s, (d) 89 to 95 s, search 1 s, clean-up 21 to 28 s |
   | solve | 54 to 67 s |
   | full cycle | final: solved 12 of 12 three times, a second solve changes nothing, setup on the solved VM starts new; once more with the internet cut |
   | tutorial | final: all 24 `run` commands in one terminal of `learner`; afterwards the task is untouched |
   | must fail, only their own line | `\|\| true`, goes back but green, red without a way back, no `--timeout`, `kubectl wait`; scan after the push, without `--exit-code`, CRITICAL only, base image only, pushed under another name first, deployed before the scan; `latest`, one replica, Recreate, no probe and no `preStop`; applied by hand (old image); Secret not applied, not encrypted for Nodira; administrator's kubeconfig, also only for the Secret, also with a log that says `deployer`; `apply` and then `set image`, back to "the commit before"; a login without an end; a database without a disk (its pod is left alone) |
   | two lines | image and all applied by hand: not live, and the Secret doesn't arrive |
   | the administrator, and the job hides the refusal | the login can't be known then: an INFO says so, and "a push is live" fails |
   | must pass | back with the old commit's manifest, five jobs, `set image`, server-side apply, Kustomize, a Dockerfile with stages and an alias, image with digest, both keys in `data` and all of the file encrypted, `stringData`, probe on `/api/products`, `apt-get upgrade`, the newer base image `21-jre-noble` brought up to date; with 60 more versions in the registry |
   | leaks, each found with its place | password in a log, in a deleted file, in the image, in base64; the administrator's kubeconfig; an age key |
   | the token `REGISTRY_TOKEN` | can't push code, read or change secrets, make tokens or read private repositories; a log shows printed secrets as `***` |
   | killed (`kill -KILL`) | while the database restarts, after the push, live, at the scan, never ready, on the way back, while putting back: the next check passes, all as before. A learner's newer commit stays, with an INFO. Two checks at once: the second says so |
   | broken VM | cluster stopped, Docker and Gitea stopped, folders gone or links to `/etc`, namespace being deleted, setup killed, check killed, base image gone: a good start each time, 86 to 112 s |

   Faults that the tests found:
   - *A full disk.* Every push leaves about 130 MB, and at about 90 percent k3s stops pods (after some 90 runs here). Now setup
     removes Docker's build cache (61 → 36 percent on the full VM), and above 80 percent the check removes old build cache and the
     runner's copies of images that the registry has, and says so. When k3s reports DiskPressure, the check stops before it pushes or
     deletes anything of its own (after a killed check, the clean-up runs first): before, it deleted the database's pod, and k3s started no new one. 9.3 to 9.5 call `devlab_cap_shop_room` too: 9.3 and 9.4 push
     nothing, but take pods away, which would not come back.
   - *`hello-repo.sh`, for Modules 5 and 8 too:* a bare `return` in an EXIT trap gives the status from before the trap, so after a
     **failed** check its images and its state stayed. A cancelled job lives on for up to 3 seconds and still does its
     `rollout undo`, after the clean-up had put the Deployment back; now the clean-up waits until the runner works on none of
     the check's runs. After 30 seconds it stops with an INFO, and the next check goes on. The list of images was one page of 50.
   - *Found by CI, not here:* lab 5.2 failed on 4cee49b. `check` runs its command in a new bash, which knows only exported functions, and
     `devlab_hello_images` had got an inner function that 5.2 and 8.5 don't export. So "the registry has the image" failed, and the
     lines "gets no image" passed without looking. Both labs export it now. Shown in a plain bash with a stubbed Gitea: with the old
     exports a present image is not found, with the new ones it is, and a missing one isn't. A search through every `check.sh` found no other lab with this gap.
   - The check began while a rollout was still going on (`kubectl wait` in the pipeline): now it waits up to 30 seconds. With a new
     database pod it waits 60 seconds for the shop, not 20.
   - A log could say `devlab-check-login: deployer`. Now only the Deployment itself proves that login.

   *Accepted gap:* what a wrong pipeline pushes under another image name stays in the registry when its tag isn't the check's commit. It
   can't be told apart from the learner's own images, so nothing is deleted.

   **Not tested:** Modules 5 and 8 with the changed `hello-repo.sh` in a VM here (labs-e2e runs them; on 4cee49b, 5.2 failed, see above), arm64, the lab in devlab's
   own pages and with the CLI, the job in CI.

   Decided while writing (on the owner's behalf, for review):
   - *Start:* `REGISTRY_TOKEN` is there already. It belongs to an account `pipeline` of its own, in a team of `acme` that may only
     write packages; so whoever reads it can't push code. It can still delete the state of 9.1, which is a package too; the README says so.
   - *Files:* the manifests are complete, and the image has the word `VERSION` for the commit. The two tests are in `capstone.sh`, not
     in the lab's `files/`: the setups of 9.3 to 9.5 need them too. The first run is green before the learner starts.
   - *Names for 9.3 to 9.5:* `devlab_cap_with_pipeline` is the end of 9.2; `devlab_cap_shop_settings` points `hello-repo.sh` at
     `acme/shop`; `$DEVLAB_CAP_SHOP_STATE` (root only) keeps the password and both age keys for the checks. `.sops.yaml` covers all of
     `k8s/` (D77).
   - *Order of the pipeline:* Secret, database, wait, shop. Without its database the shop ends at the start, and the restarts may cost
     more than the 60 seconds. The first deploy ever has no old version to go back to; hint 2 says so.
   - *(e), whose login it is:* only the API server knows. For the time of the check, two ValidatingAdmissionPolicies refuse the image of
     commit (a), and the Secret with the key that (a) adds, from everybody but `deployer` and Kubernetes' own controllers, and says who it was; the check reads that name in the
     job's log. They count only after they have refused the administrator in a dry run. After a killed check they stay
     until the next one deletes them by their label: until then, the administrator can't change the Deployment (`rollout restart`) or
     the Secret while the check's version is in it, and the refusal says so. *Instead:* a webhook of the check's own (a server and a
     certificate more), or reading Gitea's stored secret (says nothing about what the pipeline uses).
   - *(d)'s version* has a filter that answers 503 to all but the liveness probe when the database is PostgreSQL. So any HTTP probe on
     the shop sees it, and the tests, which use H2, don't.
   - *(a) also carries one more key* in the encrypted `k8s/secret.yaml`: only a pipeline that decrypts and applies the file brings it into
     the cluster. The clean-up takes it out again.
   - *(c)'s line* is preceded by `USER 0`, or it couldn't write if the image has another user.
   - *A login without an end date* in `shop` (a Secret of the type `service-account-token`) fails a line of its own; the README says
     so. That the token itself has an end date can't be seen.
   - *The database's new pod:* the check deletes it only if it has a PersistentVolumeClaim, with an order and a product of its own that
     it removes with `psql` afterwards. Meanwhile it searches the image and proves (c)'s finding, to save time.
   - *The search for secrets* also looks for logins of the cluster (tokens of ServiceAccounts, the administrator's key), and into every
     layer of the newest image. Accepted gaps: older images, layers in zstd (an INFO), and a token of the registry.
   - (d) isn't begun when 280 seconds are over, and its wait ends at 440, so the check ends before its limit; not beginning is a FAIL with
     its reason. Measured, (d) begins after 111 to 126 seconds; the slowest check of a wrong pipeline took 310 s (no `--timeout`).

   From two early reviews (security, code; before any VM run): the search for secrets survives damaged tokens, archives and layers, has limits
   for size and memory, and fails its line when it ends early; failed calls of `kubectl` or Docker are no answers any more; the reference
   pipeline takes its logins off the runner; the images of a killed check under another name go too.
   *Accepted gaps:* a gate with `--severity HIGH` alone passes (the planted hole is HIGH, and a CRITICAL one would need another build and
   run); logins of the cluster are searched only as they are, not in base64.
7. **Lab 9.3** (security-reviewer: the walls, the probes, the CA). **Results** (2026-12-24 to 26, VM `spike-cap`, Windows 11, HCS):
   setup 89 and 147 s, on the solved VM 163 s; the check before the solution 40 s, FAIL with a reason on each line; `solve.sh` 59 and 69 s;
   the solved check 29 to 33 s, four times in the full cycles and once after a restart of the VM; a second `solve.sh` 3 s, and still green.
   Every command of the tutorial ran as the learner. Two were changed: right after "Ready" the Service gave no answer (5 of 5 times), and `wget`
   was finished before `kubectl` could connect (5 of 6 times).

   | Series | Result |
   |---|---|
   | 38 wrong solutions and faults, 13 routes around the walls | each fails only its own lines, with a reason |
   | 13 other right solutions | pass: seven policies as `kubernetes_manifest`, `ipBlock`, redirect, IngressRoute, RSA, a passphrase, an intermediate CA, `stringData`, a new database pod, a rollout that goes on |
   | killed (`kill -KILL`) at 12 moments, the group and the script alone | the next check passes, all as before (30 to 38 s). When nobody checks, the walls are back after three minutes |
   | full disk, 14 planted keys, 9 broken VMs | the check stops before it touches anything; each key found with its place; a good start each time, 135 to 152 s (241 s with the base image gone) |
   | behind the walls | a push, a bad version and its way back (no request fails), an order in the database, the pager |

   What the last series and the two reviews of the final state changed: the walls come back also when only port 80 is silent; the check waits up
   to 45 s for two ready pods; a name in a route such as `3232235777` made `curl` leave the VM (it reads it as an address), so the check
   asks with `--connect-to` and refuses such names; a rule with anything but `Host`, `HostRegexp`, `Path` and `PathPrefix` fails with that
   reason instead of being skipped; a list of routes that is cut off counts as none; limits for the number of names, the size of all logs and each
   call that puts a policy back. Policies that the check doesn't put back, because the learner has built others meanwhile, are named.

   Answers of this cluster: a closed way says "connection refused" at once. Traefik refuses `ExternalName` services. It **does** follow
   endpoints written by hand, also to Gitea on the VM: a known gap, and the README says so. The pipeline's `deployer` may not
   write endpoints, only the learner as admin can. Tried on the author's computer before, with made-up data: the search for
   private keys (57 cases), the check's look at HTTPS against a small TLS server (16 cases; it showed that a name only in the CN was
   accepted, now it isn't), the reference pipeline and Ingress as YAML, and the edits of the test scripts on the reference policies.

   Decided while writing (on the owner's behalf 2026-12-23, for review):
   - *Names:* fixed are only `~/ca/ca.key`, `~/ca/ca.crt`, `shop-tls` and `k8s/tls.yaml` (D77). `devlab_cap_with_walls` is the end of 9.3; its
     parts `devlab_cap_walls_code`, `_walls_ingress`, `_walls_pipeline` are there for 9.4 and 9.5. `solve.sh` uses the same code.
   - *Who reaches whom* is asked by `devlab_cap_probes` in 25 ways at once, and never read from the policies. A result "unknown" fails with
     the reason: the check doesn't pass what it could not test. DNS is open for every pod as far as the check cares; all of `kube-system`
     may be the source or the DNS target.
   - *A `podSelector: {}` as the source* is found by a pod in `shop` with a free way out (`devlab_cap_free_out`), on the shop and the database.
   - *(3)*: the check deletes **one** pod of the shop instead of starting the Deployment anew: nothing has to be taken back, and the
     other pod goes on serving. It needs two ready pods, else the line says so.
   - *HTTPS* is asked with Python and `~/ca/ca.crt` as the only CA: `curl --cacert` may also use what the VM trusts. The name has to be in
     `subjectAltName`, as browsers want it. The CA itself needs 30 days too.
   - *The CA's key:* only you may read it, and it belongs to `ca.crt`. With a passphrase it passes, without the comparison.
   - *`k8s/tls.yaml`* opens with the pipeline's and Nodira's key, and its certificate is the one that the server shows.
   - *Plain HTTP:* 404 or a redirect; no answer that only the shop gives. A closed door counts only while the shop's pod itself answers
     (asked through the API server).
   - *Paths:* 14 spellings of `/actuator`, `/chaos` and an unknown page, over HTTP and HTTPS. `POST /chaos/reset` is the only one that
     does something, and it only switches off. For another host name nothing may answer: the check reads the names and paths in every Ingress,
     IngressRoute and HTTPRoute and asks for them too (80 at most). Before the review, only one made-up name was asked,
     and a second Ingress for `admin.test` opened `/chaos` unseen. A real pattern in `HostRegexp` can't be asked, and fails with that reason.
   - *Plain TCP and UDP:* no `IngressRouteTCP`, `IngressRouteUDP` or their Gateway kinds at all, apart from what k3s brings: nothing in this lab
     needs one, and there Traefik sees no names, paths or certificates. A kind that the cluster doesn't have is skipped.
   - *`api@internal` and `forwardAuth`:* tested, not closed. `k8s.sh` is shared with Module 4, and `deployer` needs routes for its work. So no
     IngressRoute may name a service `…@internal`, and no Middleware may use `forwardAuth`; the README says both and why. It stays open that
     `deployer` *could* make such a route: this line sees it only at the next check. Closing it for good needs an admission policy: a candidate for 9.5.
   - *(7):* the check saves all policies, takes the state's lock, plans, deletes, applies from a fresh clone, compares names and content, and asks all
     25 ways again. What doesn't come back is put back by the check at once, by a systemd unit three minutes after a kill, or by the
     next check. Until then everything is open. The helpers `devlab_cap_policies_keep`, `_away` and `_back` are there for 9.4 and 9.5 too.
   - *Private keys (8):* PEM and age keys in every object of both repositories, commits of old runs, and all logs; as text, or in base64 once or
     twice. A match says where, never what. A log that was not read to its end fails the line; only "404" means that it is gone.
   - *After the early reviews:* the server's key must not be the CA's. The reference CA is good for `.test` only, and README and tutorial say never
     to import it. A closed door counts when the connection is refused or TLS is ended, or for another HTTP status; no answer in time is
     "could not be tested". Plain HTTP passes only while HTTPS brings the products. Each block has a time limit of its own, and the part
     with the policies doesn't begin after 270 s.
   - *The server's key* is encrypted from `~/ca` straight into `k8s/tls.yaml`; open, it never lies in the repository.
   - Lines that need walls print "Not tested yet" (INFO) while there are none (D80).

   Accepted gaps: policies with `generate_name` fail, because they come back under another name; a DNS rule without a target that opens only UDP (TCP is asked); ports other than those asked; data hidden in names that the
   cluster's DNS passes on; the CA's key encrypted in a file of its own in Git; two `from` blocks instead of one, if the
   first lets in all of `kube-system`; that the pipeline, not a hand, brought the Secret; a key in an archive or a third time in base64; a commit
   of `acme/infra` that a force push has taken away (that repository has no runs that name it). Not tested: a Gateway of the learner's own (an HTTPRoute at the Gateway of k3s is asked).
8. **Lab 9.4.** Run in a VM on 2026-12-26 (Windows, Hyper-V, 4 GB). Before that on this computer, with made-up data and the real programs
   (Prometheus, `promtool` 3.13.7, `amtool` 0.35.1): the program that judges the rules, with 27 sets of rules; the check's reading of targets,
   alerts and the state (`jq`); the reference and the start files; both `promtool` tests of the tutorial.

   Decided while writing (on the owner's behalf 2026-12-23, for review):
   - *Start:* `devlab_cap_monitoring_start` adds to the end of 9.3: `monitoring.tf` with both Deployments and Services, and `monitoring/*.yml`, which say
     almost nothing. The pager runs. A hash of the ConfigMap in the pod's template starts a new pod when a file changes; with a mistake in a
     file, `tofu apply` gives up after 90 seconds. *Instead:* a reload over HTTP (one more way through the walls), or waiting for the kubelet (over a minute).
   - *End:* `devlab_cap_with_monitoring`. Everything is in `acme/infra`, also the headless Service `shop-pods`; `acme/shop` doesn't change. The way
     Prometheus → shop is a resource of its own (`prometheus_to_shop`), so 9.5 can leave it out of the code (its fourth broken joint).
   - *Fixed names:* only the Deployments, Services and ports in `monitoring`, and the pager's address with `/page`.
   - *Time of "the shop is gone":* 40 s was no room; the estimate is 50 now, and the sum stays honest: 245 s solved, 460 s at worst. The windows in the
     task stay as in 7.6. The errors begin before second 230 (200, and what old alerts need to end), the shop goes away before second 370; later the check says that it was too slow.
   - *The rules* are the ones that Prometheus has loaded. The made-up numbers are **all** that it has at that moment, and only the shop's are changed: so a
     rule may use any number, for example `absent(jvm_info)`. "Away for 10 seconds" is played twice: the targets don't answer, and they are gone.
     An alert that already fires with healthy numbers is named as that, and then nothing is broken for real: it would swallow the page. In the
     healthy numbers, answers and work go on; counters of errors stand still.
   - *The number of errors contradicts their share:* 3 % at a busy hour are 360 errors in 30 seconds, 8 % at a quiet hour 10; the real ones are about
     60. So no limit on the number passes. *Limits:* 20000 series (then the check says so), 1 GB of memory (`systemd-run --scope`), 60 seconds.
   - *8 % errors have to ring*, too, or a rule with "more than 40 %" would pass; 3 %, with 20 % of 404, must not.
   - *An alert that calls somebody else* (a ticket, a watchdog) is left out, but only if `amtool` and Alertmanager's own file say so for certain. The file comes
     from the pod, because the API hides the addresses.
   - *That no made-up outage rings is no FAIL*, only the reason (INFO) when the real outage doesn't ring: the real thing decides.
   - *What rang for the errors* doesn't count as "the shop is gone", unless the made-up numbers say that this alert rings for both.
   - *"Resolved"* means: nothing that rang since the errors began is still open.
   - *Before the errors*, no alert that calls the pager may fire, and no chaos may be left on: an old alert would swallow the new page.
   - *Walls:* 46 probes at once, 44 when Prometheus finds the pods through Kubernetes (then neither the DNS nor the API is asked for it). Each port
     that is opened is also asked on the internet: a rule with `ports` but without `to` opens it to everywhere. A pod with a free way out, in `shop` and in
     `monitoring`, sees whether the *receiving* side lets too many in. Traefik must not get to Prometheus or Alertmanager either. None of the check's pods has the shop's label, and all are gone before the first fault.
   - *Rights:* 19 questions to the API server about the ServiceAccounts of both Deployments: secrets, pods of other namespaces, new pods, changes, everything. To read
     services and endpoints in `shop` is fine too. *Instead:* 9.1's complete list of rights; it is long, and here nobody has to write a Role at all.
     The reference and the start mount no token.
   - *SRV records* (the default of `dns_sd_configs`) give names like `10-42-0-7.shop-pods…`: they count as the pod's address.
   - *The name of the Service ends with a dot* in the reference: without it, `/etc/resolv.conf` makes longer names first, and offline their "no answer" could keep
     old targets alive.
   - *Policies made by hand* fail: their names are compared with the policies in the state (a Deployment of the same name doesn't count). What an apply brings back is 9.3's and 9.5's part.
   - *A chaos command for learners:* through the API server, as administrator. No door is opened for it.

   Accepted gaps: a Service or Role that somebody made with `kubectl` isn't found (9.5 finds it by building everything again); "resolved" after the outage
   is not waited for; a rule that looks at the date or at `ALERTS`; the same alert name for a ticket and a page counts as a page; that UDP to other DNS servers
   is closed (TCP is asked); `for: 15s` of the error alert: its numbers are already an average of 30 seconds, so from outside 0 and 15 seconds look
   nearly the same (that the other alert is patient, the 10 seconds show); a right that is on none of the 19 questions.

   Measured in the VM:
   | What | Result |
   |---|---|
   | setup from a clean VM / solve | 178 s / 5 s |
   | check: at the start / solved | 36 s / 120–166 s (estimate: 245 s) |
   | the errors ring / are over / the outage rings / new pods are targets | after about 36 / 30 / 40 / 20 s |
   | targets of a shop with 0 pods | gone after 0–9 s, with and without the dot, online and offline: `up == 0` stays silent for real, too |
   | a new pod is a target | after 14 s |
   | the judge | 358 series, about 30 MB, 1–2 s |
   | real errors in 30 s | 59 (assumed: 60) |
   | a mistake in a file | `tofu apply` gives up after 92 s; the old pod keeps running |
   | a new `tofu apply` | rings nobody |
   | Prometheus → shop closed | the targets stay `up`, because the open connection lives on; the check's own probe and the new pods show it |
   | tutorial | all 10 `run` commands in one terminal of `learner`; one fails on purpose, and the text says so. Afterwards the task is untouched |
   | other right solutions / wrong solutions | 10 cases pass, and 3 with strange names of alerts / 37 cases fail with their own lines |
   | killed (`kill -KILL`) at nine moments, the group and the script alone | the next check passes, all as before (130–170 s) |
   | killed, and nobody checks | the pods are back after 182 s, the errors off after 4 minutes. What stays until the next check: a note on the disk, the check's own finished pods, and its name as owner of `replicas` |
   | killed during the outage, and the VM restarted | the shop is at 0 pods until the next check, which brings it back and passes (184 s) |
   | broken VM | cluster, Docker or Gitea stopped, folders gone or links to `/etc`, namespace being deleted, setup killed, check killed (also during the outage), base image gone, pager masked: a good start each time, 215–266 s |
   | full disk | at 95 % the check stops after 2 s with the reason and touches nothing; it passes when there is room again (Kubernetes needs about five minutes for that) |
   | what leaves the VM during a check | nothing (recorded with `tcpdump`); the pager doesn't answer from the computer |

   Found in the VM or by the reviews, and changed:
   - *An alert that only Alertmanager still has:* after an outage and a `tofu apply`, the new Prometheus never tells Alertmanager that the old alert is
     over. It stays for about 4 minutes and swallows the next page, so a right solution failed. `devlab_cap_forgotten` ends such alerts before the first
     fault (only when that isn't certain and the pager stays silent, an INFO says so), and only those that Prometheus doesn't know as firing.
   - *Two alerts with the same labels* are one for Alertmanager: it reports only the end of the later one. `devlab_cap_pages` counts that for both.
   - *Numbers of pods that are gone* stay in Prometheus for some minutes; the made-up numbers leave them out, or the shop would never be away.
   - *Questions to a pod*, and turning its errors on and off, go through `devlab_cap_ask`: `kubectl get --raw` and `create --raw` follow a redirect of
     the pod to any address, as root of the VM. Limits: no redirects, only status 200, seconds and bytes. 9.3 uses it, too.
   - *Names of alerts with spaces, quotes or commas:* `amtool` gets every value in quotes. Without them it prints a warning in front of the receiver, and an
     alert that calls the pager was taken for one that doesn't; `alert add` could even make a new alert.
   - *The lock of a killed check:* while the check waited for the pager in `$(…)`, and in the pipe to the probes, bash kept a copy of the lock in that subshell, up to 90 seconds
     longer than the check. The next check then said that another one is running. Now the subshell closes it first.

   One more accepted gap: a rule that looks back 5 minutes (`[5m]`) passes. It rings and it ends in time, so it does what the task asks.
   And an older one: the pager (`mon.sh`, Module 7) has no limit for its file, so whoever breaks into Alertmanager could fill the VM's disk. The
   check reads the file with limits of time and memory.
   The README's own command for errors (`kubectl create --raw`) follows a redirect, as the check's did: here the learner asks their own pod.
   Not tested: arm64, an 8 GB computer.
9. **Lab 9.5.** Tested in the VM on 2026-12-27; the results stand below.

   Decided while writing (on the owner's behalf 2026-12-24, for review):
   - *Start:* `devlab_cap_rebuild_start` = the end of 9.4 without the resource `prometheus_to_shop`, four orders for a new product with random numbers, `pg_dump`,
     then `devlab_k8s_create`, and a lock of "sam@sams-laptop". The way made by hand is never really made: with the cluster, it would be gone anyway.
     Gitea, its registry, the state and the Docker network (the pager's address) don't belong to the cluster, and stay. `~/secrets/db.env` is removed: the
     password is in Git now, encrypted.
   - *The backup* is SQL with `--clean --if-exists`, so it works before and after the shop has made its own empty tables.
   - *Joint 4, corrected:* Prometheus finds the pods but gets no answer. So "the shop is gone" rings although all is well, and real errors never do. Hint 1 asks
     for both.
   - *Nothing made by hand:* a line of its own (`devlab_cap_by_hand`). Everything of 16 kinds in `shop` and `monitoring`, and ClusterRoleBindings for their logins (also for the groups of them), has to
     be in the state, in a YAML file of `acme/shop`, or named in its workflow, a script, a JSON file or a `kustomization.yaml`; or belong to something else, or come from Kubernetes. This closes 9.4's gap
     with a Service or Role: a rebuild alone finds it only on the *next* rebuild. The ConfigMap `price-list` of 9.1 may be made again or not: it was in no
     repository and in no backup, and the README says that it is lost.
   - *The walls are probed after they were deleted and applied*, so the probes show that the *code* makes them; and during the tests of the check's commit, so it
     costs no time. 35 probes at once, the short version of 9.3 and 9.4, also ways without a target or without a port. If the new version's rollout
     begins before they end, and something isn't right, they are asked once more on the new pods.
   - *The time, corrected twice:* 255/430 s forgot the wait for the old version in the clean-up; with it, and with the walls on their own, it was 300/510. Three cuts
     (after the early reviews): "resolved" is left out (9.4 tests it, and no joint depends on it), the walls are probed during the commit's run, and the
     clean-up doesn't wait for the pods: the next check waits for them itself, up to 45 s (`DEVLAB_HELLO_BACK_WAIT=0`; other labs as before). Now 225 s solved, 430 at
     worst, as estimates; measured are the times in the table below. devlab kills a script 600 s after its start and leaves 10 s for a clean-up, so all limits count from the start, also
     after a restart of the VM: policies before second 110, the commit before 190 with its full 180 s, the errors before 405, no wait after 500. Later than
     that, a step isn't begun, and the check says so.
   - *What the logins may do* (`devlab_cap_may`): 13 questions about `deployer` and 11 for each login of the monitoring, in one request, with the groups. Without it,
     `cluster-admin` for `deployer` in the code would pass, because the name is right. 9.1 has the complete list.
   - *One trap:* `devlab_hello_check_trap cleanup`. The clean-up takes back policies, errors, the lock, the admission rule, and last main and the Deployment.
   - *The pipeline's login* is told by the API server: one admission rule on the check's own image, as in 9.2; before it counts, it has to refuse the administrator.
     `deployer` is said only when the check's version has reached the Deployment; a line in a log can be printed by any job.
   - *The runbook* is judged by three things: it is there, it isn't empty, it has none of the secrets. No search for words.
   - *Shared code:* 9.5's own parts are in two blocks of `capstone.sh`. The checks of 9.2 to 9.4 stay as they are; they could use
     `devlab_cap_login_rule` and `devlab_cap_by_hand` later.

   A check that still runs when a setup begins, looked at for the whole series: **no problem through devlab.** A setup on a used VM runs only after the VM was
   stopped and restored to `clean`, which ends every check; "Continue" runs no setup; and no check starts while a job runs. Only somebody who starts
   `setup.sh` by hand (the tests) can meet it. Smallest fix, proposed and not built: at the start of `devlab_ci_reset`, `fuser -k -KILL
   /run/devlab-check.lock` (only the check's own shell holds that lock), before the notes of the check are deleted.

   Left out: an admission policy against routes to `api@internal` (9.3's candidate). It would be new material for the learner, a second repository of rights to
   explain, and a fifth joint in a check that has no time left. 9.3's gap stays as it is described there.
   Accepted gaps: a thing made by hand with a name that the workflow, a script or a JSON file mentions (`shop`, `deployer`) counts as made by the pipeline; other kinds (PodDisruptionBudgets,
   Leases) and other namespaces aren't looked at; logs of the pipeline aren't searched for secrets (9.2 and 9.3 do that); a token of Gitea that the lab doesn't know, inside base64 (as a login for the registry has it); an edit by hand of something that
   is in `acme/shop` is seen only where another line looks (image, HTTPS, walls); whether the backup was played back or the orders typed in again.

   Measured in the VM (`spike-cap`, Windows 11, 2026-12-27):
   | What | Result |
   |---|---|
   | setup from a clean VM / on the solved VM / solve | 219–225 s / 288 s / 66 s (limit 900 s, estimate 520) |
   | check: at the start / solved | 8 s / 101–141 s, at most 189 s when a commit is slow (estimate 225 s) |
   | in a solved check | walls deleted and back at second 11–22, probes over at 22–34, commit live at 68–78, pager at 104–115, clean-up 5 s |
   | Sam's lock | `tofu plan` shows Who and ID; `force-unlock` opens it |
   | the platform again | 20 to add, 5 s; an apply from the empty cluster needs no second run |
   | the pipeline with the old login | red at `kubectl`: `x509: certificate signed by unknown authority`; "Re-run" after the new secret works |
   | without the way Prometheus → shop | both targets `down`, "connection refused"; "the shop is gone" rings although all is well |
   | the backup into a running shop | under a second, no error in the log, products and orders answer |
   | tutorial | all 12 `run` commands in one terminal of `learner`; one fails on purpose. Afterwards the task is untouched |
   | wrong solutions / other right solutions | 32 cases fail with their own lines (13 of them on the final version, 19 on the one before the last fixes), and 3 where the cluster gives no answer / 11 cases pass (110–125 s; a commit that needs nearly 3 minutes: 189 s) |
   | killed (`kill -KILL`) at 13 moments, the group and the script alone | the next check passes, all as before (101–141 s) |
   | killed without walls, and nobody checks | all policies are back after 3 minutes |
   | killed in the rollout, then a setup | a good start; nothing of the old cluster comes back |
   | ended with TERM, as after 600 s | the clean-up needs 6 s, all as before |
   | the learner's own `tofu` holds the lock during the check | their lock stays |
   | three checks, one right after the other | all pass (130–140 s) |
   | broken VM | cluster, Docker or Gitea stopped, folders gone or links to `/etc`, pager masked, setup killed after 100 and after 235 s, a check of 9.2, 9.3 or 9.4 killed: a good start each time, 284–312 s |
   | full disk | at 97 % the check stops after 3 s with the reason (k3s itself evicts pods then, also the database's; its data stays), and passes when there is room again; k3s needs about five minutes for that |
   | internet cut | setup 272 s, solution 74 s, solved check 131 s, all lines pass |
   | a check right after a restart of the VM | begun 8 s after the start: passes the first time, 156 s; the next one 139 s |

   Found in the VM or by the last reviews, and changed:
   - *Hint 2* named `tofu plan -refresh-only`: on an empty cluster it ends with an error (`for_each` over names that nobody knows yet). Taken out; the plain plan shows the same.
   - *What couldn't be tested passed:* when Alertmanager had no ready pod at the wrong moment, or the cluster gave no answer once, a line was left out, and
     nothing failed. Now a last line, "everything could be tested", fails if something was left out and nothing else has failed.
   - *A login of `kube-system` with all rights* came through the check's rule and counted as `deployer`, in 9.2 too. Now only `deployment-controller` comes
     through, which writes the number of the version into a Deployment.
     Tried in 9.2 in the VM: the solved lab passes (248–261 s), and with such a login only its line fails.
   - *The pager's other ways* (from the shop, from another pod in `monitoring`) are probed, as in 9.4.
   - *Tokens that the lab doesn't know:* every word of 40 hex characters that is no object of the two repositories is asked at Gitea, as in 5.2; the learner's
     password counts, too.
   - *The lock:* four more subshells close it.

   Not tested: arm64, an 8 GB computer.
10. *(Only if needed)* **labs-e2e split** (release-engineer): `9a` = 9.1–9.3, `9b` = 9.4, 9.5. This
    step has to build it: Module 8 stayed in one job (52 min 31 s with all eight labs), so neither
    `labs-e2e-modules.py` nor the workflow can split a module today. It needs a list of labs per part in the matrix, a
    self-test that every lab is in exactly one part, and a report name per part.
    **Not needed** (2026-12-27): with all five labs, Module 9's job took 51 min 39 s and 57 min 36 s, Module 8's 57 min 48 s and 50 min 51 s (#118). Both are close: the next lab in one of them needs the split.
11. **Prepare v0.8.0** (release-engineer; security-reviewer: everything since v0.7.0): notes, README (seven modules
    and the Capstone), 9.2 and 9.5 by hand with the packaged app on Windows. **No tag without the owner's yes.**

    **Packaged app on Windows 11** (2026-12-27; built from the release branch, with its own home folder and new VMs; the
    solutions were run over SSH):
    - *The first start of `cap` failed:* it took 32 minutes (1.8 GB, parts at 0.25 MB/s), and Multipass gives up after 29. The
      next Start would have deleted the VM and downloaded everything again. Now devlab goes on waiting (D93, #120). Tried with
      Multipass's limit made short: `cap` (2 minutes; 1486 s with the setup of 9.2; an earlier version of the fix), `lab1`
      (30 s; 122 s in all; the final version, with a short wait) and `cap` again (30 s; 1773 s; the final version: it asked
      the VM every 16 to 17 seconds for 27 minutes, and got an answer every time).
    - 9.2 and 9.5 ran with that first test build: the labs' final files, the app with the earlier version of the fix.
    - *9.2:* 3 of 5 lines pass before, all 12 after (252 and 234 s); solution 66 s. After a reset it fails again.
    - *9.5:* fails before, all 17 lines pass after (118 and 120 s); solution 61 s. After a reset it fails again.
    - The start page and the pages of all five labs open; `devlab list` shows both labs as done.
    - The final code with the normal limits: lab 1.1 goes on in the VM made before, and its check fails as it should; the pages of
      9.5 and 1.1, VMs and Settings open.

    **Security review of everything since 0.7.0** (2026-12-27, by reading): nothing blocking, high or medium. The small points are
    fixed (9.5, 9.2's login rule) or in the notes under "Known limits". The OK holds for #118 (a6a7f8a) and #120 (526ce52).

    **Yes for this release:** the owner, 2026-12-24.

    *Released (2026-12-27):* tag `v0.8.0` on 52f2874 → `release.yml` built all eight packages, smoke-tested the app on each
    of the four systems, and published them with `SHA256SUMS`. The downloaded Windows zip matches its checksum, starts,
    lists 65 labs and opens the pages of the Capstone. For all eight files, GitHub's own digest is the one in `SHA256SUMS`;
    the other seven were not downloaded.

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
- Kill the check (`kill -KILL`) while main holds its commit, while policies, quota or RoleBinding are deleted, while errors
  are on, while the shop is scaled to 0, while the check's "outside" exists and while the state is locked. The next check
  passes, and `main`, policies, replicas, lock, network namespaces and registry are as before.
- Time each check against D80's table, solved and at the start, and write the numbers into the plan.
- Learner's work after a killed check (new commits on top) isn't lost.
- `tofu.sh`: wrong SHA-256 of the binary and of the zip refused; a second install does nothing; self-test without internet.
- Defaults: a `k8s`, `ci`, `sec` and `mon` made from this branch behave as before (`k8s` publishes no 443).
- `labs-e2e-modules.py self-test`; a change of `vm-lib/tofu.sh` selects module 9 only.
- No outside account: `grep` the module for hosts other than the lab's; run a lab with the internet cut.

## What Module 6 can reuse
`vm-lib/tofu.sh` (OpenTofu, pins, offline mirror: a cloud provider is one more zip), the state in Gitea with lock and
encryption, 9.1's tutorial as the base of "Terraform basics" (so 6.4 can go straight to networks and machines), the checks
"plan is empty", "drift is repaired" and "imported, not made again", and the pipeline with a narrow login. Module 6
itself isn't planned here; that it is simulated locally and free is the owner's decision.

## Risks
1. **First boot and memory** were measured on one computer (step 2, d and e): 10 to 18 minutes on the same day. `ci`'s first boot was 1198 s
   on another day; on a slow connection `cap` (about 2 GB) can come near the 30 minutes, or over it. Then D80 (a).
2. **Long checks** in one web request (D80, question j).
3. **Gitea's state registry** is young (merged 2026-04-06 for 1.26). The spike and 9.1 showed no fault that needs a
   fallback; D72 names the other ways.
4. **NetworkPolicy timing**: a new pod may have no network for a moment, or a new policy may count late, so checks wait
   and try again instead of judging the first answer.
5. **`tofu apply` in a check runs the learner's code.** It runs as `learner`, never as root, in the throwaway VM.
6. **The registry of Terraform** may, by its terms, serve only Terraform (secondary sources; the terms themselves couldn't be
   read). devlab never contacts it: OpenTofu's own provider builds come from GitHub.
7. **arm64** isn't tried on real hardware (D25). All pins have arm64 builds.
8. **Prometheus images** are on Docker Hub (and quay.io with other digests). `mirror.gcr.io` serves the pinned digests
   today; if one drops out there, a slow Docker Hub can fail the first boot, as in M11.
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
