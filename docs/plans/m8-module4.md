# Plan: M8 — Module 4 "Kubernetes" → v0.4

**Done (2026-12-16):** v0.4.0 released (steps 1–10 below).

Status: **approved** (2026-12-15): the owner took D34–D42 and the smaller choices as recommended.
Step 1 wrote them into project.md (§2, §4, §5, §7, §11, §12.2, §13, §14, §17).

## Goal
Learners run apps on a small but real Kubernetes cluster: look around it, deploy and expose an app,
roll a release out and back, add health probes, move configuration and passwords out of the
image, scale under load, route HTTP to several apps, share a cluster safely, and finally repair
four broken workloads. Nine labs on one VM, `k8s`, which runs a three-node k3d cluster. Released
as **v0.4**.

**Done when:**
- every Module 4 lab (4.1–4.9) passes the real-VM cycle `start → check FAIL → solve → check PASS
  → reset → check FAIL` (`LabCycleVmTest`), locally (Windows/HCS) and in the `labs-e2e` Module 4
  job; Modules 1–3 stay green;
- `devlab lint` and shellcheck are green;
- every lab has `TUTORIAL.md` (6.7), `README.md`, 3 hints and `solution/`; every `run` command of
  every tutorial has been run on a real `k8s` VM as `learner`;
- `apps-v0.4.0` is published (go-hello with a visible version, SHA-256);
- v0.4.0 is published by `release.yml`, and 4.2, 4.6 and 4.9 were done by hand with the packaged
  app on Windows (HCS). macOS/Linux as in D25 (CI build + smoke test) unless a machine is available.

## Design

### Course
`labs/course.yaml` gets module 4: `dir: 04-kubernetes`, title `{ en: "Kubernetes", uz:
"Kubernetes" }`, in the first lab PR (step 5). Lab format, `VmProvider`, URLs and CLI don't change.

### The cluster (D34–D37)
```
k8s VM (Ubuntu 24.04, 4 CPU / 4 GB / 25 GB)
└── Docker Engine (D27, as in Module 3)
    ├── registry                 registry:3 on 127.0.0.1:5000 + the cluster's Docker network
    ├── k3d-devlab-serverlb      VM ports 80 → cluster port 80
    ├── k3d-devlab-server-0      control plane (API on 127.0.0.1:6443 of the VM)
    ├── k3d-devlab-agent-0       worker
    └── k3d-devlab-agent-1       worker
```

Versions, read from the projects' release pages and registries on 2026-12-15:

| Part | Pin | Source | Download (amd64) |
|---|---|---|---|
| k3d | v5.9.0 | GitHub release binary, SHA-256 pinned for amd64 + arm64 | 25 MB |
| k3s (node image) | v1.37.3+k3s1 (k3s `stable` channel) | `rancher/k3s` on Docker Hub; the same index digest is on `ghcr.io/k3s-io/k3s` (fallback) | 93 MB |
| k3d helper images | k3d-proxy 5.9.0, k3d-tools 5.9.0 | `ghcr.io/k3d-io`, by digest | 40 MB |
| k3s system images | Traefik 3.7.19, CoreDNS 1.15.0, metrics-server 0.9.1, klipper-helm/lb, local-path, pause | `k3s-airgap-images-<arch>.tar.zst` of the k3s release, SHA-256 | 182 MB |
| kubectl | v1.37.3 | `dl.k8s.io`, SHA-256 pinned | 62 MB |
| k6 | 2.4.0 | `grafana/k6` image, by digest | 36 MB |
| App images | temurin 21 JRE, postgres 17, nginx, alpine, registry:3 | Module 3's pins (D28) | ~280 MB |

With Docker (94 MB) and `shop.jar` (45 MB) that is **~0.86 GB per VM creation** (Module 3: ~0.7 GB).

- `vm-lib/k8s.sh` (new): `devlab_k8s_install` (k3d + kubectl, bash completion),
  `devlab_k8s_images` (pull/load by digest, build the app images, push to the local registry),
  `devlab_k8s_cluster` (create + wait until nodes, CoreDNS, Traefik and metrics-server are ready),
  `devlab_k8s_reset` (setup: wait for a pristine cluster; delete and create it when a lab has
  already used it), and the check helpers below.
- `vm-lib/docker.sh`: `devlab_docker_pull_all` takes an image list, so this VM skips Maven, Python
  and Redis. Module 3's list and behaviour don't change.
- `learner` gets `~/.kube/config` (mode 600, cluster-admin). Root has its own copy for setup/check.
- **Nodes pull from the local registry.** k3s's `registries.yaml` makes `registry:5000` the first
  mirror for `docker.io`, so learners write ordinary names (`nginx:1.30-alpine`), nothing hits
  Docker Hub's limit, and each node stores only what it runs. Our own apps are
  `registry.localhost:5000/shop:1.0` etc.; learners already know that registry from lab 3.7.

### Labs (refined §13 table)
All labs: `vms: [k8s]`, `profile: lite` (fixed VM size, D34), namespace `default` unless stated,
setup as root and idempotent. Learners write YAML in `~/k8s/` and `kubectl apply` it.

| ID | Diff. / min | Requires | Scenario (setup) | Learner does | Check verifies |
|---|---|---|---|---|---|
| 4.1-explore-cluster | easy / 25 | 3.1 | A pod with a random name in one of three random-named namespaces prints a token in its log; another carries the label `devlab/find=me` and a random annotation | Find: control-plane node, Kubernetes version, number of nodes, the token (`kubectl logs -n`), the annotation (`-l`, `describe`); write `~/answers/cluster.txt`; run a pod `hello` from `nginx:1.30-alpine` | Answers equal the API's values; pod `hello` is Running and Ready with that image |
| 4.2-deployment-service | easy / 35 | 4.1 | go-hello 1.0 in the registry; empty `~/k8s` | Deployment `hello` (3 replicas, label `app: hello`, CPU/memory requests and a memory limit) and ClusterIP Service `hello` (80 → 8080); delete a pod and watch it come back | 3 ready replicas of the right image; requests + limit set; Service has 3 endpoints; the check's own client pod gets answers from ≥ 2 pods via `http://hello`; the check deletes one pod and 3 are ready again within 60 s; `kubectl diff -f ~/k8s` is clean (the files match the cluster) |
| 4.3-rolling-update | medium / 35 | 4.2, 2.9 | `hello` 1.0 running with a readiness probe; images 1.1 (good) and 1.2 (listens on the wrong port, so it never becomes ready) | Set `maxUnavailable: 0`, `maxSurge: 1`; roll out 1.1; roll out 1.2, see it stall while 1.1 keeps answering; `rollout undo`; write down the failed revision | Strategy values; 1.1 on every pod; the ReplicaSet history has 1.2 (it was really tried) with 0 pods now; rollout complete; the answer; during a `rollout restart` made by the check, 100 % of its requests succeed |
| 4.4-probes | medium / 35 | 4.3 | shop Deployment (2 replicas) without probes: restarts give errors, a hung JVM is never replaced | Startup, readiness (`/actuator/health/readiness`) and liveness (`/actuator/health/liveness`) probes; sensible thresholds | The three probes, with liveness **not** on `/actuator/health` or readiness (INFO: a database outage would restart every pod); no failed request during the check's `rollout restart`; the check freezes one JVM (`SIGSTOP` from the VM): its pod leaves the endpoints and its container is restarted |
| 4.5-config-secrets | medium / 40 | 4.4, 2.7 | PostgreSQL given as a StatefulSet with a volume claim; shop runs on H2 with a password typed into its Deployment | ConfigMap `shop-config` (`DB_URL`, `LOG_FORMAT`), Secret `shop-db` (user, password); shop and PostgreSQL read them; remove the plain password | Values come through `configMapKeyRef`/`secretKeyRef` or `envFrom`; the password isn't in any Deployment, StatefulSet or ConfigMap; PostgreSQL has shop's tables and a session from a shop pod; an order placed by the check survives deleting the shop and PostgreSQL pods |
| 4.6-autoscaling | hard / 40 | 4.4 | shop with probes but no CPU request; a k6 script in a ConfigMap and a Job manifest for it | Add a CPU request and limit; HPA `shop` (`autoscaling/v2`, 1–4 replicas, CPU target, short scale-down window); run the k6 Job, watch `kubectl get hpa -w`; try `/chaos/cpu` and explain why only one pod got hot | HPA targets shop, min/max/metric, shows a current CPU value (not `<unknown>`); the check runs its own k6 Job: desired replicas go above the minimum and the new pod becomes ready; the Job is removed |
| 4.7-ingress-gateway | hard / 45 | 4.2, 2.4 | `hello`, `hello-next` and `shop` with Services; Traefik with its Gateway provider on and a ready `Gateway` | Ingress `shop.lab.internal` → shop; HTTPRoute `hello.lab.internal` → hello, 90/10 split with `hello-next`; header `X-Canary: true` → always `hello-next` | Through the VM's port 80 by host name: each name reaches its app, an unknown name gets 404; Ingress class `traefik`; HTTPRoute is `Accepted` and `ResolvedRefs`; over 200 requests 4–20 % reach `hello-next`; with the header 100 % |
| 4.8-share-the-cluster | hard / 40 | 4.2 | Two teams in `default`; `agent-1` needs maintenance | Namespaces `team-a`, `team-b`; ResourceQuota + LimitRange in `team-b`; PodDisruptionBudget for `team-a`'s `hello`; drain `agent-1`, leave it cordoned | Quota values, and an over-quota pod is refused (server-side dry run); a pod without requests gets the defaults; PDB allows 1 disruption at most; `agent-1` is cordoned with only DaemonSet pods; `hello` is fully ready on the other nodes |
| 4.9-break-fix-pack (B) | boss / 60 | 4.4, 4.5, 4.8 | Namespace `prod`, four broken apps: CrashLoopBackOff (Secret key misspelt, so shop can't log in to PostgreSQL), ImagePullBackOff (a tag that doesn't exist), a Service whose selector matches nothing, a Pending pod (asks for more CPU than any node has) | Fix all four with `describe`, `logs --previous`, `get events`, `get endpoints`; keep the data | All pods ready and not restarting for 20 s; each Service has endpoints and answers; images are the released ones; PostgreSQL data intact (count + checksum; claim UID unchanged); no Deployment deleted to "fix" it; INFO if no notes were written |

### Checks for Kubernetes work (D40)
Same idea as D31, in `vm-lib/k8s.sh`:
- **Read the API, not the files**: `kubectl get -o json | jq`. `kubectl diff -f ~/k8s` is the one
  place the learner's files count (4.2, 4.3), because "apply from files" is the lesson there.
- **Prove behaviour** with the check's own client pod (`devlab-check-*` label, images already in
  the registry) or a request to the VM's port 80.
- **No side effects**: everything a check creates has the check label and is deleted in the `trap`
  and at the start of the next check. Checks that restart or freeze pods wait until the workload
  is ready again, so a second Check gives the same result.
- Waits use `kubectl wait`/`rollout status` with a timeout, never a bare `sleep`. 4.4 and 4.6 need
  the longest check timeouts (proposed 240 s; the spike fixes them).

### Demo apps (D38)
- **go-hello**: optional `APP_VERSION` env, shown in `GET /` ("Hello from go-hello 1.1 on
  hello-7d9…"), so learners see a rollout happen in `curl`. Unset = today's output, so Module 2 is
  unchanged. Released as `apps-v0.4.0`; only Module 4 uses that pin.
- App images are built **in the VM** at creation: `hello:1.0/1.1/1.2` (`FROM scratch` + the
  binary, ~8 MB, starts instantly) and `shop:1.0` (released jar on the JRE image, as in 3.2).
- go-hello carries 4.2, 4.3, 4.7 and 4.8 (light); shop is used where its health groups,
  database and CPU use matter (4.4, 4.5, 4.6, 4.9).

### Engine change (D41), small
Found while planning, partly open since M7:
- `MultipassProvider.LAUNCH` and `DefaultLabEngine.CLOUD_INIT_TIMEOUT`: 20 → 30 minutes. M7 measured
  7–8 minutes at 20 Mbit/s for 0.7 GB; this VM downloads more and also creates a cluster.
- One log line before the silent first boot: "First start of k8s: installing software and
  downloading images. This can take several minutes on a slow connection."
- Module 2 VMs keep `shop.jar` in `clean` too (as #52 did for `docker`), so Reset stops
  downloading it.

### CI (D42)
The Module 4 job appears in `labs-e2e` by itself. One 4 GB VM fits the hosted runner. Split the
job only if it passes 60 minutes (as D33).

## Files
- create: `labs/04-kubernetes/4.1-explore-cluster/` … `4.9-break-fix-pack/` — 9 labs
- create: `vms/k8s.yaml`, `vms/k8s-cloud-init.yaml` — VM and its first-boot steps
- create: `vm-lib/k8s.sh` — install, cluster, reset and check helpers
- change: `vm-lib/docker.sh` (image list as a parameter), `vm-lib/apps.sh` (`apps-v0.4.0` pins)
- change: `vms/web-cache-cloud-init.yaml`, `vms/db-cache-cloud-init.yaml` as needed, `vm-lib/shop.sh`
  — `shop.jar` in Module 2's `clean`
- change: `apps/go-hello/` — `APP_VERSION` + test
- change: `devlab-core/…/vm/MultipassProvider.java`, `…/engine/DefaultLabEngine.java` + tests,
  `LabCycleVmTest.java` (its Start/Reset wait must exceed the new limit)
- change: `labs/course.yaml`, `README.md`, `project.md` (§4, §7.1, §7.4, §11, §12.2, §13, §14, §17)

## Steps (one PR each, in order)
1. **project.md**: the approved decisions and the Module 4 table. *Done when:* docs PR merged.
2. **Engine change** (D41) + Module 2 jar cache. *Done when:* unit tests green, Module 2 labs green
   in labs-e2e, and a 2.2 Reset log shows no jar download.
3. **go-hello `APP_VERSION`**, tag `apps-v0.4.0`, pins. *Done when:* release published with
   `SHA256SUMS`; Module 2 still uses `apps-v0.2.0`.
4. **`k8s` VM + spike** with a temporary lab, on HCS and in CI (security review: downloads, digests,
   ports). Measure and write down here:
   - (a) memory: idle cluster; 4.5's stack; 4.6 at 4 shop replicas. Also try a 3 GB VM;
   - (b) **the cluster comes back** after VM stop/start and after restoring `clean`, and how long
     until it is ready (node IPs, Traefik, the registry);
   - (c) time and download of the first boot, also at 20 Mbit/s; disk in the VM and on the host;
   - (d) k3d 5.9.0 with k3s 1.37 on Docker 29's containerd image store; pushing images that were
     pulled by digest; nodes pull only from the local registry with the internet blocked;
   - (e) Traefik's Gateway provider through `HelmChartConfig`, and the weighted split;
   - (f) time for HPA to react and for a frozen JVM to be restarted → check timeouts;
   - (g) does a quota refuse a server-side dry run; do Docker's and the cluster's subnets clash with Multipass's network.

   *Status (2026-12-15):* done, see "Spike results (step 4)"; no stop condition hit.
   *Done when:* the VM launches cleanly on both and the numbers are recorded. **Stop and re-open
   the decision** if 4 GB isn't enough (D34), the cluster doesn't survive a restart (D36), or
   nodes still need Docker Hub (D37).
5. **Labs 4.1, 4.2** + `course.yaml`.
6. **Labs 4.3, 4.4.**
7. **Labs 4.5, 4.6.**
8. **Labs 4.7, 4.8.**
9. **Lab 4.9** (boss).
   *Done when (5–9, each):* cycle green locally and in CI; lint + shellcheck green; tutorial `run`
   blocks exit 0 as `learner`; Check twice gives the same result and leaves nothing behind; setup
   on a solved VM gives the starting state; the wrong solutions below fail only their own lines.
   *Status (2026-12-16), steps 5–9:* done. All nine labs pass the full cycle in labs-e2e
   ([run](https://github.com/Abdurokhman-Kahramonov/devlab/actions/runs/49625742993), 52 min, so no
   split is needed, D42) and on Windows (9 of 9, 33 min); every tutorial command was run as
   `learner`, and the wrong solutions fail only their own lines.
10. **Release v0.4**: version, README (Module 4, hardware), release notes, 4.2/4.6/4.9 by hand with
    the packaged app on Windows, security review, tag.
    *Status (2026-12-16):* Windows by hand (packaged 0.4.0 app image, own data folder, Windows 11,
    HCS, Multipass 1.17, fresh VM): doctor all OK. **4.2** start 349 s (VM creation) → 0/10 → solved
    → 10/10 (check 8 s) → reset → 0/10; **4.6** start 76 s → fails → solved (19 s) → all pass (check
    96 s) → reset → fails; **4.9** start 85 s → 3/12 (the lines about the healthy database, and `web`,
    whose pods are fine) → solved (13 s) → 12/12 (check 29 s) → reset 87 s → 3/12. UI: 401 without
    the login code, a code works once, a foreign Host gets 421, pages of 4.2, 4.9 and Settings 200;
    listens on 127.0.0.1 only. Security review of everything since 0.3.0: nothing to fix (server,
    token, terminal and SSH code unchanged; every new download is checked by SHA-256 or digest).
    All pins are the newest stable versions.
    *Released (2026-12-16):* tag `v0.4.0` → `release.yml` built, smoke-tested and published all eight
    packages and `SHA256SUMS`; the downloaded files all match it.

## Tests
- Unit: the two new limits; the first-boot line appears only when a VM is created; go-hello with and
  without `APP_VERSION`.
- Helpers on a real VM: a wrong SHA-256 or digest is refused; `devlab_k8s_reset` after a mess
  (deleted CoreDNS, cordoned node, extra namespaces, deleted cluster) gives a ready, clean cluster.
- Wrong solutions, at least: 4.2 selector that doesn't match, no requests; 4.3 `set image` to 1.1
  without ever trying 1.2; 4.4 liveness on `/actuator/health`, no readiness; 4.5 password moved to
  the ConfigMap, shop still on H2; 4.6 no CPU request (`<unknown>`), `maxReplicas: 1`; 4.7 50/50
  split, Ingress without a host; 4.8 cordoned but not drained, quota in the wrong namespace; 4.9 each
  fault left alone, PostgreSQL's volume deleted and recreated.

## Decisions (approved 2026-12-15)

| # | Topic | Options and trade-offs | Recommendation |
|---|---|---|---|
| D34 | `k8s` VM size | (a) **fixed 4 CPU / 4 GB / 25 GB** on both profiles; (b) §7.1's `big`, 6 GB: comfortable, but unusable on an 8 GB computer; (c) 3 GB: kinder to 8 GB hosts, probably too tight for 4.6. | **(a)**, with (c) tried in the spike. On an 8 GB computer this module will be tight; the README says to close other programs. |
| D35 | Cluster | (a) **k3d: 1 server + 2 agents**, k3s 1.37 stable; (b) one node: ~0.5 GB less, but drain, spreading and "a node is gone" can't be taught; (c) k3s on three VMs: most realistic, 3× the memory and downloads. | **(a)** (as §2 says). All versions and checksums pinned, bumped by PR. |
| D36 | When the cluster is created | (a) **at VM creation, part of `clean`**; setup recreates it only if a lab already used it; (b) in every setup: always fresh, but extra waiting at every Start/Reset. | **(a)**. A learner's VM must survive a restart anyway, so this adds no new requirement; the spike proves it. |
| D37 | Images inside the cluster | (a) **local `registry:3` as first mirror for `docker.io`**; (b) `k3d image import`: stores every image three times and has an open bug report with containerd image stores; (c) pull from Docker Hub: rate limits and slow Resets. | **(a)**. |
| D38 | Shop image: GHCR or built in the VM? | project.md contradicts itself: §11/§12.2 plan a GHCR image of shop, while §4 says devlab never redistributes third-party binaries, and that image would contain Java and Ubuntu. (a) **build it in the VM, drop `shop-image.yml`**; (b) publish to GHCR and accept the licence duties. | **(a)**. In Module 5 learners push to **their own** GHCR, which is the lesson there. |
| D39 | Gateway API in 4.7 | (a) **Traefik's Gateway provider switched on by devlab; the learner writes one Ingress and one HTTPRoute**; (b) the learner also configures Traefik: more k3s-specific than useful; (c) Ingress only: misses where Kubernetes is going. | **(a)**. k3s 1.37 already ships the Gateway API resources. |
| D40 | How checks prove it; load tool | (a) **API state + behaviour from the check's own pods; k6 runs as a Job in the cluster from its official image**; (b) grading YAML files: rejects valid styles, accepts things that don't work. | **(a)**. |
| D41 | Engine | (a) **first-boot limits 20 → 30 min, one log line, Module 2 jar cache**; (b) leave it: slow connections may fail to create this VM. | **(a)**. |
| D42 | CI | (a) **existing matrix, no registry login**; split above 60 min; (b) one job per lab. | **(a)**. |

Smaller choices (approve with it): cluster name `devlab`; the control plane also runs pods (k3s's
default); API server and registry only on the VM's loopback; no Helm, k9s or dashboard in this
module; no TLS/cert-manager; README shows `kubectl` in full, the tutorial mentions the `k` alias.

## Risks / open questions
- **The cluster after a restart** is the biggest one: every "resume" depends on it. Fallbacks: a
  fixed Docker subnet, then a systemd unit that runs `k3d cluster start`, then D36 (b).
- **Right after Start on a resumed lab** the cluster may need a moment before `kubectl` answers.
  Setup doesn't run on resume, so the tutorial says what "connection refused" means there.
- **k3d 5.9.0 is from June 2026** and older than k3s 1.37; I found no report of a problem, but also no
  confirmation. Fallback: k3s v1.36.7 (the previous minor, still maintained).
- **An open k3d issue (#1731) lists vulnerable Go libraries in 5.9.0.** It runs only inside
  throwaway VMs with nothing exposed but port 80; move to the next release when it appears.
- **Timing checks** (4.4, 4.6, the 4.7 split) can flake on slow hosts: wide limits, waits on
  conditions, and repeated CI runs before merging.
- **Memory on 8 GB computers** (D34) can't be tested here; this machine has 32 GB.
- **arm64**: every pin has an arm64 build, but none is tested (as D25).
- Versions older than three weeks at release time are re-checked in step 10 (a k3s 1.37.4 release
  candidate is already out).

## Spike results (step 4)

Run 2026-12-15 on the main Windows dev machine (Windows 11 Pro, 32 GB RAM, Multipass 1.17.0, HCS) in
a throwaway VM `k8s-spike` (4 CPU / 4 GB / 25 GB, the helpers copied in), deleted afterwards.

- **(a) Memory (D34 holds).** Idle cluster: 1.4 GB used, 2.5 GB available. PostgreSQL + one shop:
  1.8 GB used. Four shop replicas (320-330 MiB each) + PostgreSQL + k6 at 1400 requests/s: lowest
  available 992 MB, no OOM kill. That is about 2.9 GB in use, so a 3 GB VM has no room left and was
  not tried.
- **(b) The cluster comes back (D36 holds), with one fix.** Docker gives containers addresses in
  start order, so every boot shuffled the nodes' IPs: ready after 45, 122 and 177 s. With each
  container's address pinned (`devlab_k8s_pin_addresses`; the registry outside Docker's pool): 30-35 s
  in 6 of 6 boots (four after stop/start, two after a restore), and 29-35 s in 5 of 5 with an
  earlier variant of the pinning. Pinning only the nodes
  isn't enough: the registry then took the control plane's address once and the cluster stayed down.
  Creating a cluster takes 70-75 s, so using the one in `clean` is also the faster way.
- **(d) Versions and images (D35, D37 hold).** k3d 5.9.0 + k3s 1.37.3 + Docker 29.10.1 work. Images
  pulled by digest push with `--platform`. Docker allows plain HTTP for the exact name `localhost`
  only, so devlab pushes to `localhost:5000`; the nodes use `registry.localhost:5000`. With outbound
  ports 80/443 rejected, hello, nginx, alpine, PostgreSQL and k6 all start (hello: 13 s), and a wrong
  tag gives a clean "not found" in the events, offline too.
- **(e) Gateway (D39 holds).** The provider is on through `HelmChartConfig`; k3s creates GatewayClass
  `traefik` and Gateway `kube-system/traefik-gateway`. A 90/10 HTTPRoute sent exactly 20 of 200
  requests to the second backend, the header rule 20 of 20; an unknown host gets 404.
- **(f) Times for the checks.** HPA: first CPU value 39 s after creation; under load 1 -> 2 replicas
  after 29 s, 4 ready after 61 s. A frozen JVM (`SIGSTOP` from the VM): not ready after 9 s, restarted
  after 46 s (a frozen process ignores SIGTERM, so the 30 s grace period passes first), ready again
  after 66 s. Check timeouts of 240 s fit.
- **(g) Quota.** A server-side dry run is refused with "exceeded quota". The nodes' network is
  172.28.0.0/16, pods 10.42.0.0/16, services 10.43.0.0/16; no overlap with Multipass.
- The broken hello 1.2 stalls a rollout as intended: its pod runs but never gets ready, the three old
  pods keep serving.
- **(c) First boot and disk.** 4.3 GB used in the VM after creation; 7.1 GB after the spike's
  workloads. Whole engine cycle with a temporary lab (create, setup, check, solve, setup again,
  Reset): 776 s on HCS, 598 s in labs-e2e (QEMU/KVM), where creating the VM took 2 min 39 s.
  Waiting for the cluster in Start/Reset: 18 s / 22 s on HCS, 27 s / 27 s in CI. A throttled
  20 Mbit/s run was not made: the pinned downloads add up to ~0.86 GB, about 6 minutes at that
  speed, well inside the new 30-minute limit (D41).
- **Helper failure cases** (run in CI, 49613838599): a wrong SHA-256 and a wrong image digest are
  refused and leave nothing behind; a push to the registry is refused (read-only); after CoreDNS
  was deleted and a node cordoned, and after the whole cluster was deleted, `devlab_k8s_reset` gives
  a clean, ready cluster (73-75 s); after `systemctl restart docker` the cluster is ready in 30-31 s,
  3 of 3; shellcheck clean.
- Good to know for the labs: after `set image`, `rollout undo` on an applied Deployment prints a
  warning that the next `kubectl apply` may behave unexpectedly; 4.3 teaches editing the file and
  applying it. `kubectl get events -A` shows a "node has been rebooted" warning per VM start.

## Review of 2026-12-16
After the release of v0.5.0, the agents code-reviewer, security-reviewer and tester went through this
module. Fixed since then:
- **Wrong solutions that passed**: 4.5 with a wrong key of the right Secret, 4.7 with an Ingress or
  HTTPRoute that serves only `/`, 4.9 with a shop that keeps its orders in memory.
- **Correct solutions that failed**: 4.2 with files of `kind: List`, 4.4 with slow but allowed probes,
  4.9 with a finished test pod of the learner in `prod`.
- **4.5**: an interrupted check left its order in the learner's database; the next check now takes it
  back.

Sources: [k3d releases](https://github.com/k3d-io/k3d/releases),
[k3s release channels](https://update.k3s.io/v1-release/channels),
[k3s networking and Gateway API](https://docs.k3s.io/networking/networking-services),
[k3d image import issue #1538](https://github.com/k3d-io/k3d/issues/1538).
