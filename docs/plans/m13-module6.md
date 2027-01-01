# Plan: M13 — Module 6, AWS & GCP → v0.9

Status: **written on the owner's behalf (2026-12-27), for review.** The spike's questions are answered (table under step 2): nothing stops the plan. The labs come one by one, first 6.1; those in `labs/06-cloud` are done.
Fixed by the owner: everything is simulated on the learner's computer and free; no cloud account, card, token or sign-up;
no LocalStack; real-cloud exercises only as optional extras that are never checked; build without waiting for approval of
this plan. The architect decided the rest (D81–D92, project.md §17). Publishing v0.9.0 needs the owner's own yes.

How sure a statement is:
- **[web]** read on 2026-12-27 at the page in "Sources". The long pages were read through a tool that summarises, so step 2b
  reads the few sentences a lab depends on again, in the original.
- **[review]** found by the code review of this plan in Floci's source, its advisories or the registries (2026-12-27).
- **[assumed]** not checked anywhere.
- **(a)**, **(b)** … that question of the spike; its answer is in the table under step 2.
- **[spike]** measured on 2026-12-27 in the VM `spike-cloud` (Ubuntu 24.04, amd64, 2 CPU, 3 GB, on Windows/Hyper-V).

## Goal
The learner meets the cloud without a bill: accounts and rights, servers, files, a managed database, a network with a load
balancer that heals itself, the monthly bill, and the same ideas on Google Cloud. They use the real tools (`aws`, OpenTofu with the
`aws` and `google` providers) against an emulator inside a VM. Each lab says what the emulator doesn't do. Eight labs, about 8 hours.

**Done when:**
- 6.1–6.8 pass the real-VM cycle `start → check FAIL → solve → check PASS → reset → check FAIL` in `labs-e2e` and locally
  (Windows/HCS); all other modules stay green;
- `devlab lint` and shellcheck are green; every lab has `TUTORIAL.md`, `README.md`, 3 hints and `solution/`; every tutorial
  `run` command was run on a real VM as `learner`;
- every README has a section "What is different in the real cloud", and no check line claims more than the emulator really does;
- each lab's wrong solutions fail only their own lines, its other valid solutions pass, and a check killed at three moments is
  repaired by the next one;
- 6.1–6.8 start, solve and check with the VM's internet cut (after its first boot), and nothing needs an account;
- `tester` and `code-reviewer` have seen every PR, `security-reviewer` steps 2a, 2b, 3, 5, 6, 9 and the release;
- v0.9.0 is **prepared**. It is tagged only after the owner's yes.

## Which emulator
What the labs need: machines that really run a program, a firewall that really closes a port, rights that are really refused, a
load balancer that really forwards, a real PostgreSQL. A tool that only remembers API calls can't show any of this.

| Tool | Licence, version | What really runs | Rights (IAM) | Verdict |
|---|---|---|---|---|
| **Floci** [web] | MIT; 2.7.0 (2026-12-15); a release every two weeks, 32,700 stars | EC2 = a Docker container that runs the user data, with SSH keys and the metadata address; security groups filter packets **if switched on**; ALB forwards HTTP and checks health; Auto Scaling starts and replaces; RDS is a real PostgreSQL | enforced **if switched on**: identity, resource, boundary and session policies, conditions | **chosen** (D81) |
| AWS Emulator, from AWS itself [web] | CC0; 1.0.x since 2026-11-11, several releases a day | API first; its guide says fidelity of what services *do* varies. Nothing found that EC2 instances run | the guide says: not evaluated as on AWS, bucket policies not checked, "don't use it to test security" | no: 6.1–6.3 would teach something false. Telemetry is on by default. Look again before v1.0 |
| MiniStack [web] | MIT; 1.6.4 [review] | RDS and ALB; `run-instances` gives a container's address. Security groups: nothing found | with `AUTH=true`; details not found | **plan B** if the spike rejects Floci |
| LocalEmu [web] | Apache-2.0, a fork of LocalStack; v1.4.0 [review]; 15 commits, 237 stars | EC2 as containers, packet filter | with a setting | no: a small, young project with few users |
| Moto, server mode [web] | Apache-2.0 [assumed]; 5.2.7, image 107 MB | nothing; it answers API calls | "very basic", after a number of free calls | no: no machine, no traffic |
| LocalStack [web] | needs an account and a token since 2026-03 | — | — | out (owner) |

| For Google Cloud | What it offers | Verdict |
|---|---|---|
| Google's own emulators [web, a second-hand list] | Pub/Sub, Firestore, Datastore, Bigtable, Spanner. No machines, no Cloud Storage, no IAM | no: for programmers, not for this module |
| **floci-gcp** [web] | MIT; 0.16.0 (2026-12-16), 77 MB. Cloud Storage and Cloud Run (a real container), IAM enforced for both if switched on (Cloud Run: only its management). Compute Engine as containers, optional. **Not there:** managed instance groups, load-balancer traffic, firewall filtering, traffic splitting, the "who may call" check of Cloud Run | **chosen, for one lab** (D82) |

What speaks against Floci, and what we do about it:
- It is young and fast, and has had many holes: 38 advisories, 9 of them critical, one of these a way around the enforcement of rights [review]. The 18 of
  2026-12-15 (3 critical, that way around among them) are fixed in 2.7.0 [review], so **2.7.0 is the lowest version allowed**. Only the newest release gets fixes. So: pinned, bumped before each devlab
  release, reachable only inside a throwaway VM, its web console off (one of the advisories).
- A machine **without** a role gets the all-powerful `test` keys in its environment [spike]. So `s3get` and the checks take keys only from the metadata address (D86).
- An action that it doesn't know is **allowed**, and the key `test` is always allowed [web]. So a check never trusts one "allowed", and
  every refusal is tried for real (D86). The spike tried 133 actions of the labs as a user without rights: 132 were refused, only `sts get-session-token` was allowed, and that needs no right on AWS either.
- Its author says that it sends no telemetry [web, a blog post]. In ten minutes of `tcpdump` it connected to nobody [spike].

## What can be taught truthfully
| Topic of the old outline | Here |
|---|---|
| 6.1 MFA, budget alert, IAM | IAM users, groups, roles, keys: real, 6.1. MFA: real, 6.1 [spike]. **Budget alert: reading only**, because the emulator stores budgets but has no costs, so no alert can ever come |
| 6.2 EC2 and security groups | real, 6.2 |
| 6.3 S3 and RDS for shop | real, two labs: 6.3 and 6.4. **Not real:** Multi-AZ, and security groups in front of the database (written down, not filtered) |
| 6.4 Terraform basics | dropped: 9.1 teaches them. 6.5 has a short start |
| 6.5 VPC, ASG, ALB | real, 6.5. **Not real:** security groups in front of the ALB, private subnets (every machine gets out), scaling by load, "unhealthy" machines being replaced (only missing ones are) |
| 6.6 Compute Engine with an instance group | dropped: floci-gcp has no instance groups, and Google's load balancer carries no traffic there. Instead 6.7: Cloud Storage, a service account and Cloud Run |
| 6.7 a managed data or AI service | data: 6.4. **AI: dropped**; a fake model teaches nothing |
| new | 6.6: the bill and the clean-up; 6.8: a boss fight |

## Decisions
All: *decided on the owner's behalf 2026-12-27, for review.*

**D81 — AWS is Floci** (2.7.0; since 2026-12-31 2.8.0), as a container pinned by index digest, from Docker Hub, then `mirror.gcr.io`, which
has both emulators' digests [review]. Never below 2.7.0 (advisories, above). *Instead:* its program for Linux from GitHub: no Docker Hub, but 413 MB, not 101. AWS's own emulator has the best name, but says itself that it
isn't for testing rights.

**D82 — Google Cloud is one lab,** with floci-gcp (0.16.0; since 2026-12-31 0.17.0). Cloud Storage, a service account, Cloud Run; no Compute Engine. The tutorial has a table
AWS ↔ Google Cloud. *Instead:* no Google lab at all (then the module's name is wrong), or two labs on an emulator below version 1.0
that can't carry them.

**D83 — One new VM, `cloud`,** fixed 2 CPU / 3 GB / 20 GB on both profiles; 3 GB are enough: at least 1.8 GB were free, with six machines, a balancer and a database (1.9 GB during `tofu apply` alone) [spike]. *Instead:* `docker` has 2 GB, and older
`docker` VMs would download 0.7 GB at every Start (the problem of D65); `cap` is full and takes 10 to 18 minutes to create.

**D84 — Tools:** AWS CLI v2, 2.44.8, from AWS's versioned address (Ubuntu 24.04 has no package [assumed]). AWS publishes a PGP signature, no checksum: the bump PR
checks the signature (key `FB5D B77F D5C1 18B8 0511 ADA8 A631 0ACC 4672 475C`, valid until 2027-07-01; "Good signature" for 2.44.8 [spike]) and pins the SHA-256. OpenTofu as in D70, with
the providers `aws` 6.75.0 and `google` 8.12.0 in OpenTofu's builds, in the offline mirror of D71, on `cloud` only; the bump PR checks the signature of their `SHA256SUMS` (`gpg --verify`, the key is in `tofu.sh`). Unpacked, `aws` has 815 MB and `google` 141 MB [review], and
from a mirror of zip files every `tofu init` would unpack them again into the learner's folder. So these two lie **unpacked** in the mirror, and `init` only links to them: for `aws` 0.5 s
and 28 KB per folder, not 3.3 s and 778 MB [spike]. The zip is checked, unpacked and deleted. **No `gcloud`:** a big download, and it wants a login; 6.7
uses OpenTofu and `curl`. *Instead:* only OpenTofu and no `aws`: but the CLI is what people use to look at things.

**D85 — One machine image of our own.** Floci lets a file map an AMI id to a Docker image. Ours replaces Floci's own catalog (`FLOCI_SERVICES_EC2_IMAGE_CATALOG_PATH`), and names our image as the default as well: for an id that it doesn't know, Floci starts the
default image, and with its own catalog that was a download of Amazon Linux from `public.ecr.aws` [step 4]. `ami-devlab`
is built in `clean` from D28's `eclipse-temurin:21-jre-noble` (Ubuntu 24.04) with `openssh-server`, `socat`, `ca-certificates`, `curl`, `jq`,
`go-hello`, `shop.jar` and a small `s3get <bucket>/<key>`, which signs with `curl --aws-sigv4`. `s3get` takes its keys **only** from the machine's role at the metadata address, never from the
environment; without a role it fails. Without an SSH server, `socat` or `curl` Floci would run `apt-get` in each machine [review]; `ca-certificates` is there for the learner's own HTTPS. So no machine downloads anything when it starts.
Two more things [spike]: user data runs only once, and Docker has no systemd, so after a stop and start the app would be gone. The image's first program therefore runs `/etc/rc.local` at every start, if it is there; the README says that
on a real server this is systemd's work, and the user data in tutorials and setups writes the app's start into that file. And `STOPSIGNAL SIGKILL`: a machine stops in 1.4 s, not in 32. *Instead:* the stock images: then each user data runs `apt install`, slowly and only with internet.

**D86 — What is real, and what isn't.** Three words, the same in every README and check: **works** (the emulator does it, the check
tries it), **written down** (stored, but has no effect here; a check may read it, and its line says "as written"), **not here** (only read about).
Switched on: rights (`FLOCI_SERVICES_IAM_ENFORCEMENT_ENABLED`), S3's rules (`FLOCI_SERVICES_S3_ENFORCE_AUTH`), signatures
(`FLOCI_AUTH_VALIDATE_SIGNATURES`), and in 6.2 and 6.3 the packet filter (`FLOCI_NETWORK_SECURITY_GROUP_ENFORCEMENT_ENABLED`); **in 6.5 and 6.8 it is
off**, so there the groups are "as written", SSH in 6.8 too: Floci's balancer has no group, and a filter that lets in only the balancer's group shuts it out (`Target.Timeout`) [spike].
**With the filter on** [spike]: `FLOCI_SERVICES_EC2_CONTAINER_IPS_ROUTABLE=true` is needed, or a machine's address is only 127.0.0.1 with a port. A machine answers at its *public* address; the private one
(172.31.x) answers nowhere, but a rule for one machine (`/32`) must name exactly the private one. A rule that names a group needs no address, so the README asks for that. **After a restart of the VM** the spike saw wrong addresses with the filter on and machines that stayed stopped.
Step 2b mended both (the machines' own address range; Floci is killed before Docker stops): 19 of 19 restarts were good. The check still looks first (`devlab_cloud_machines_ok <number>`), and "Reset" is the answer if it fails.
**A rule that was taken away stayed in one list** [step 4; until Floci 2.7.0, no longer in 2.8.0]: after `revoke-security-group-ingress` with protocol, port and source, `describe-security-group-rules` still showed the rule; only a revoke by the rule's id removed it there, too. `describe-security-groups` is right, and the packet filter follows that. So checks,
READMEs and tutorials use only `describe-security-groups`. And a revoke says `true` also when there is no such rule; AWS does that only in the default VPC, and lists the rule under `UnknownIpPermissions`.
**The `aws` command keeps the sessions of roles** in `~/.aws/cli/cache`, also after the rule was changed, and then a refusal looks like "allowed" [spike]. The checks never use that cache (D90); the tutorial of 6.1 shows how to empty it.
Requests from inside a machine use the keys of the metadata address only: the `test` keys that Floci gives a machine without a role may do everything,
and a check that used them would pass with no role at all. Before a check believes any "refused", a user of its own without rights must be refused, a stranger's request must be refused, and the root must be let in, all
at the same moment; and `sts get-caller-identity` must give exactly the expected ARN, because the key `test` is let in everywhere. Otherwise the line **fails** with "the test itself didn't work". *Instead:* everything as Floci comes: then every IAM lab passes with wrong rights.

**D87 — Topics left out:** budget alerts, scaling by load, Multi-AZ, NAT gateways, AI services, Kubernetes in the cloud, serverless functions. The
tutorials name the first four with what they do for real. *Instead:* labs whose check only reads back what was typed in.

**D88 — Place in the course, and OpenTofu.** Module 6 stands between 5 and 7 in `course.yaml`, as its number says. OpenTofu's lesson is 9.1, which many haven't seen by
then. So 6.1–6.4 use only the `aws` command, and 6.5's tutorial has two cards with what it needs (a block, a reference, `init`, `plan`, `apply`, `destroy`); state in a team,
locks, imports and drift stay in 9.1, and 6.5 says so. *Instead:* put the module after the Capstone (a boss before the lessons), or `requires: 9.1`
(sends beginners to the hardest module).

**D89 — The real cloud is an extra, in words only.** The last step of a tutorial may say "If you have an account of your own", in plain text without
Run button: what else to do there, what it can cost, how to delete it. Never needed, never checked. The READMEs say: **never type a real key
into this VM.** *Instead:* optional labs with checks: somebody pays when a clean-up fails.

**D90 — How the checks prove it.** As D48/D56/D66/D78, by result: real requests from inside machines, with the learner's own users and roles; a machine
started by the check from the learner's template; values that setup made at random; a machine taken away and waited for. What a check makes carries the
tag `devlab-check`, is noted on disk before, and is taken back in a `trap` or by the next check. A solved check takes at most 5 minutes
(D80). *Instead:* reading the configuration, which can look right and not work.
**The learner's keys in a check** [review]:
- **Root never runs `aws` on the learner's files:** a `credential_process` or a plugin in them would run as root. The few values that are needed are read as `learner`, with `env -i` and a time limit, and their format is checked. Then they are passed on in the environment,
  with `AWS_CONFIG_FILE` and `AWS_SHARED_CREDENTIALS_FILE` set to `/dev/null`. A profile with `credential_process` gets a clear message.
- **Every `aws` call of a setup or check** runs in a clean environment (all variables unset in a subshell; `env -i KEY=…` would show the keys on a command line) and with `--endpoint-url http://localhost:4566`, so nothing in the environment can send it elsewhere. OpenTofu has no such switch: it gets `AWS_ENDPOINT_URL` in the same clean environment.
- **Secrets** (keys, seeds, passwords) never stand on a command line or in the journal. Files with keys are made with `umask 077` and deleted in the `trap`. A FAIL line never shows the raw error text of `aws`. After a kill the next check removes the check's own user and its key.

**D91 — The emulator is only inside the VM.** Everything it opens is on 127.0.0.1: port 4566 (4588 for floci-gcp), the balancers' ports, SSH to
machines (2200–2299) and the machines' open ports (30000–30999). With machines, a balancer and a database running, only SSH of the VM itself was open to the outside [spike]. So no guard page (D51) and no
link in the lesson are needed. The balancers' names (`….elb.localhost.floci.io`) are answered by the public DNS otherwise [review], and not at all offline [spike], so the VM has a small resolver of its own (dnsmasq on a loopback address,
asked by systemd-resolved, as in 2.3) that says 127.0.0.1 for `localhost.floci.io`: it works offline, and no name leaves the VM [2b]. (`FLOCI_HOSTNAME` is
no way: with it a new machine didn't work.) The client's address is `http://localhost:4566`, not 127.0.0.1: `aws s3control` puts the account's number in front of the name.
**The real clouds are never asked:** the same dnsmasq answers all of `googleapis.com`, `pkg.dev` (Google's images) and `amazonaws.com` with 127.0.0.1. The metadata address 169.254.169.254 has no name; `AWS_EC2_METADATA_DISABLED` and `GCE_METADATA_HOST=127.0.0.1:1` keep the providers away from it (Google's Go library has no `NO_GCE_CHECK` [source]). `address=` alone answers only questions for IPv4: `AAAA` got "refused" and could go out, so `local=/<domain>/` stands there too, and the self-test asks for both.
It starts after the downloads of the first boot and is never opened again. Of all downloads only the AWS CLI has such a name; a repair looks up that one name at the network's own resolver and gives it to `curl` (`resolve`), still pinned by SHA-256.
Docker Hub, `mirror.gcr.io` and GitHub work with the names closed [2b]. A container on Docker's *default* bridge asks Docker's copy of the outer DNS server; the emulators and machines are on a network of their own, where the VM's resolver is asked.
**What may run and listen** [review]:
- `FLOCI_DOCKER_PUBLISHED_PORT_BIND_ADDRESS=127.0.0.1` is **required**: without it Floci takes the address from its own container, and *every* interface if it can't look there. So the container also gets no `hostname`.
- Only the services that the labs use are on: IAM, STS, S3, EC2, ELBv2, Auto Scaling, RDS. All others (Lambda, ECS, EKS, CodeBuild, SSM, Step Functions, both API Gateways, Cognito, OpenSearch, the console, …) are switched off by name, and dangerous options are written out as `false`, also where that is the default. Off are 133 of the 139 switches in 2.7.0's `application.yml` (2.8.0: 139 of 145); every start compares Floci's list of running services with the expected six, so a new one is noticed.
- **`allow-unsafe-network-exposure` can't be `false`:** the image itself sets it on Floci's command line, which beats the environment, and without it Floci refuses to start in a container [2b]. What keeps it inside is the published address, the bind address, the look at `ss`, and the wall.
- The databases' ports aren't published: the VM reaches the database at Floci's own address in the Docker network [2b].
- floci-gcp publishes some ports on every interface (Compute Engine) and starts GKE privileged. On are only Cloud Storage, IAM, its credentials, Resource Manager and Cloud Run; 6.7's code works like that [spike]. **Compute Engine can't be off:** the provider asks it for the project whenever it makes a bucket, and with its
  503 it was still waiting after a minute [spike]. So it stays with `FLOCI_GCP_SERVICES_COMPUTE_MOCK=true`: an instance made there started no container and opened no port [2b]; and `…_ALLOW_PRIVILEGED_CONTAINERS=false`. `FLOCI_GCP_DNS_CONTAINER_FALLBACK_ENABLED=false`: no public DNS servers in its containers.
- No folder of the VM goes into either container but the Docker socket, Floci's data and the one file that names the machine image.
- As a second wall, a rule in `DOCKER-USER` drops new connections to containers that come from any interface but Docker's own (as D59). Tried from a network beside the VM: a port published to all was closed, and open (200) without the rule [2b].
- `cloud.sh` stops with an error if anything but SSH listens outside loopback; the self-test looks at `ss -ltn` with machines, a balancer, a database and a Cloud Run service up.

- Docker doesn't start without the wall (`RequiredBy=docker.service`), and every start compares the whole chain, IPv6 too. If something else listens outside, both emulators are removed.
- **No lab runs foreign or attacked code in a machine:** Floci gives a machine without a role the root's keys (`test`), so whatever runs there is root of the account.
- `aws` reads files for arguments with `file://`, and the helpers run it as root: such arguments are refused unless the caller allows them (`DEVLAB_CLOUD_FILES=yes`).
- **No Docker networks for VPCs** (`FLOCI_SERVICES_EC2_VPC_NETWORKS_ENABLED=false`): otherwise Docker takes 172.31.0.1 for AWS's default 172.31.0.0/16. If Windows gives the Default Switch that network, this is the host's own address, and the VM can't be reached any more. Without them the packet filter, a rule for one private address, an own VPC, the balancer, roles and the database still work [step 3]. Machines keep their private addresses in AWS's answers; two VPCs aren't separate, which no lab claims.

The emulator's Docker socket makes whoever controls it root on the VM, but `learner` has `sudo` anyway. `AWS_ENDPOINT_URL` stands in
`/etc/environment`, so the learner's `aws` and OpenTofu go to the emulator without thinking [spike]; no keys stand there, least of all `test`. *Instead:* open to the
browser: a console that had an advisory this month.

**D92 — CI and release.** One Module 6 job, split only above 60 minutes (D42). v0.9.0 is prepared, tagged only after the owner's yes. The course has no
gap in its numbers then.

## The VM `cloud`
| Part | Pin | Download, amd64 |
|---|---|---|
| Docker Engine | D27 | 96 MB |
| Floci 2.8.0, `floci/floci` | index `sha256:092a38326ddcdee9f9c07bb1d192835951337ae7233e3c47c4e3939790a0bfea`, amd64 and arm64 | 118 MB |
| floci-gcp 0.17.0, `floci/floci-gcp` | index `sha256:db1fac9b53a9c0bb836aa80cd03a8ab9aa9c46af5a7333736f9e6a2876149c0e`, amd64 and arm64 | 81 MB |
| Floci's helpers: `alpine/socat:1.8.1.3` (open ports; `FLOCI_SERVICES_EC2_SOCAT_IMAGE`) | index `sha256:c20bdf9720e300a0bf4995b28f795e45ff76ad1ad154a659e8e5f4e8e91e9ef6`, amd64 and arm64 | 4 MB |
| the packet filter's helper, built in `clean` from `alpine:3.25` with `nftables iproute2 socat curl iptables` (`FLOCI_NETWORK_SECURITY_GROUP_ENFORCEMENT_HELPER_IMAGE`); otherwise Floci builds one itself, only with internet | base `sha256:69447917796609cfd4bc55d0e4989e311549510ca3c5ee4eb768e25dce5f78bc` | 9 MB |
| `eclipse-temurin:21-jre-noble`, `postgres:17-alpine` | D28 | 237 MB |
| Packages for `ami-devlab`, and for the VM: `dnsmasq-base` (D91), `oathtool` (6.1), `postgresql-client` (6.4); `go-hello`, `shop.jar` | Ubuntu; `apps-v0.4.0`, `apps-v0.1.0` | 82 MB for the two programs, packages ~20 MB [assumed] |
| OpenTofu 1.13.13 | D71 | 35 MB |
| provider `aws` 6.75.0 | below | 174 MB |
| provider `google` 8.12.0 | below | 42 MB |
| AWS CLI 2.44.8 | x86_64 `26bcf80dd4a42ea441b4d0e6a993bc517814e4aa2af56d9b943996148cbeae32`, aarch64 `6310548fa94e90bfa2a789495d841076a5997ae484ede67dca89c7e649a8e348` | 81 MB |

**Measured in step 2b** (amd64, three new VMs): **first boot 4 min 52 s to 5 min 16 s**, 1.0 GB downloaded (images 562 MB in 109 s, OpenTofu with providers 264 MB in 41 s, Docker 95 MB, AWS CLI 84 MB, packages 2 MB), the self-test 52 to 59 s of it. Disk afterwards 5.5 of 19 GB. Memory used with
everything of the self-test running: 0.6 of 2.8 GB.

| Pin (github.com/opentofu; the folders are computed from the checked zips) | amd64 | arm64 |
|---|---|---|
| `terraform-provider-aws_6.75.0_linux_*.zip` | `165a8e11567121976a305d34aad552e5ee0a1f971b74f005e0afd0492b0062be` | `3bbc7c2777b9cd86aa56a8c5c7fe6c2eb5db3fcfdca3b4b4325e369ba59e0062` |
| `terraform-provider-google_8.12.0_linux_*.zip` | `3d9eee56fd44148a429baee37fb6f631f5cba86b1c2f3072da9bcc2d75f7eb5c` | `c56ee8ff838446f2fea6de4676e219919c1771fef64d8b70f0b1486cfb0c4e7d` |
| all its files, `aws` | `6332e4bd65708338a7ccfd493506ed5f9defaf00303e5135b1b91aa810cd24b2` | `e33f59499ce3f7c065e79c4dfb0068f3a760e37cfe7c4c4c6d7c368b17bb1395` |
| all its files, `google` | `f0baaeed5e1dbb7978de3cea0ea2db404af7e1eec2e076aade723ece791e1ed6` | `5fb2ea11575659187fbac611a833efd593f12484f8fad802ee2eac00a6aafbbc` |

**Memory** (3 GB) [spike]: Floci 0.12 GB, a machine with the shop 0.33, one with go-hello under 0.01, PostgreSQL 0.09, floci-gcp 0.07–0.17. With six machines, a balancer and a database 1.85 GB were free; at the lowest moment of `tofu apply`
1.9 GB. **Disk:** 6.1 GB of 20 in use with all of it, 0.9 GB of that the unpacked providers. The development computer has ~34 GB free: one spike VM at a time, deleted at the end.

**After a restart of the VM** (closing the laptop, D13's resume) the learner's cloud must still be there. Floci keeps its data on disk with
`FLOCI_STORAGE_MODE=persistent`. **With the packet filter off** account, buckets, machines and database were back after every restart (one of the VM, four of Docker); only the machines' addresses are new. The *app* on a machine, and so the balancer, came back only with the image that runs `/etc/rc.local` (D85): the VM's restart and three of Docker's. In the first try, without it, the app was gone and the balancer answered 502. **With it on** it wasn't in the spike; step 2b mended that (D86), so no lab needs a Reset after a restart.

```
learner's terminal:  aws / tofu ──► 127.0.0.1:4566  Floci ──Docker socket──► containers
                                                      ├─ EC2: ami-devlab, one container per machine
                                                      ├─ ALB: a port of Floci itself
                                                      └─ RDS: postgres:17-alpine
6.7 only:            tofu / curl ─► 127.0.0.1:4588  floci-gcp ──► a container for Cloud Run
```

## Labs (refined §13 table)
All on `cloud`; setup 600 s, check 600 s as the hard limit. The company is "Acme", region `us-east-1`. **Setup** removes what an older lab left, starts an empty Floci with this
lab's settings, and fills the account.

| ID | Level / min | Needs | Task | Check verifies | Only written down, or not here |
|---|---|---|---|---|---|
| 6.1-who-may-do-what | medium / 60 | 1.3 | Everybody at Acme uses the root key. Make a group that may only read one bucket, a user in it, and a role `deployer` that only this user can take on, and only with a second factor (MFA); take away the old, leaked key of `ci-old` | With the learner's own keys: the user reads `reports`, can't write it, can't read `salaries` and, **without the role, can't write `releases`**; without a code the role is refused; as `deployer` writing to `releases` works, IAM and `salaries` don't; **a user made by the check can't take on `deployer`**; the leaked key is refused and **`ci-old` has no active key**; no user has `*` on `*` | budget alert |
| 6.2-first-server | medium / 60 | 2.4, 6.1 | A launch template `web`: image, key pair, user data that starts the app, a security group: port 8080 for everybody, SSH only from the machine `office`; start one server | The server answers with setup's random word; from `office` SSH opens, from `visitor` it doesn't, and 8080 does; a second machine that the **check** starts from the template answers too, without a hand; no key or password in the user data | user data runs once as a script, without cloud-init and systemd; no real virtual machine |
| 6.3-files-without-keys | medium / 55 | 6.2 | The bucket `acme-price-lists` is open to the world, and a program has a key in its settings. Somebody "saved money" by suspending the versions, and then a file was deleted. Close the bucket, bring the file back, switch versions on again, let the server read with its role instead of the key; hand out one file by a link that ends | A stranger's request is refused now, and a public policy can't be put on again; the file is back and equals the original (SHA-256); versions are on: a file that the check writes twice has two; on a new machine from the template the role reads `prices/` and not `contracts/`, and does nothing else; the old key is refused, and its user has no other; the link opens exactly one file | encryption at rest, storage classes, copies in another region |
| 6.4-managed-database | medium / 65 | 6.2, 2.7 | The shop's data must survive its server: make an RDS PostgreSQL, connect the shop, load the table `vouchers` from a file, take the snapshot `before-friday`, run `~/friday.sh` (the accident), bring `vouchers` back, protect the database from deletion | An order made by the check survives a **new** shop server; the snapshot, restored by the check into a database of its own, has all vouchers; in the real database `vouchers` is back with the same rows and its primary key, and Friday's orders are still there; the database is protected, and the cloud refuses to delete a copy with the same setting | Multi-AZ, automatic failover; the security group in front of the database (its line says "as written") |
| 6.5-network-in-code | hard / 80 | 6.2, 2.10 | Module 2's load balancer again, in OpenTofu: a VPC with two zones, an ALB, two servers in an Auto Scaling group. Then version 2, by a changed template | `plan` from a copy of the code is empty; everything in the lab's network is in the state, and the template in use is the one of the code (below); the ALB answers from two machines in two zones, both version 2; the check takes one machine away: most requests are still answered, and a new machine serves within 90 s; the visitors' way in is there, and the servers' group allows only the ALB's group (both as written) | NAT gateway and private subnets, scaling by load, replacing machines that are only "unhealthy", HTTPS certificates |
| 6.6-the-bill | medium / 45 | 6.2 | The bill has doubled. With a given price list (round numbers, made up): find what nobody uses (disks, addresses, snapshots, a stopped and a forgotten machine, in two regions), write down the most expensive and the sum, delete it, and give the rest owner tags | The answers equal what setup has noted; everything unused is gone, also in the second region; everything in use is the same as before (same ids); each remaining machine, disk and bucket has the tag `owner` with the name from the inventory | the bill itself: the emulator has no costs; budget alerts |
| 6.7-the-same-on-google | medium / 60 | 6.1, 6.5 | With OpenTofu on Google Cloud: a private bucket, a service account that may only read it, and the app on Cloud Run | `plan` is empty; with a token of the service account: reading 200, writing and the other bucket 403; a stranger: refused; the Cloud Run address answers with the right version; the service account has no role in the project, above all not `editor` or `owner`; the service runs as it (as written) | who may *call* Cloud Run, scaling to zero, traffic splitting; machines, firewall and load balancer of Google Cloud |
| 6.8-shop-window-down (B) | boss / 75 | 6.1–6.5 | "The site is down since the evening's change." Five faults (below); repair them **in the code**, short note `~/postmortem.md` | The ALB answers with setup's random text; after the check takes one machine away, the new one answers too; SSH isn't open to the world (as written); the leaked key is refused; `plan` is empty; the bucket isn't public; the machines' role can read only what it needs. Without a postmortem: only an INFO that reminds (as 2.12) | as 6.2, 6.3, 6.5; the packet filter is off |

`requires` uses the full ids: `1.3-users-permissions`, `2.4-apps-behind-nginx`, `2.7-postgres-remote`, `2.10-load-balancer`, and 6.x as above.

### What must fail, and what must pass
**6.1** Must fail: the user with `AdministratorAccess`; `s3:*` on `*`; a second, forgotten key of `ci-old` still active; the rights of `deployer` given to the user or the group directly; a role that
everybody may take on; a role without the condition for MFA, or with `BoolIfExists` in it; a trust policy that names `ci-old` beside `reader`; `reader` that can list or read `releases`; `deployer` with `s3:PutObject` on `*`; `iam:PutUserPolicy` on `*` for either of them. Must pass: managed or inline policies; a `Deny` for everything but `reports`; rights by prefix; the leaked keys deleted, or only inactive. The keys are read from the
learner's profiles `reader` and `deployer` in `~/.aws/config`, and the seed of the second factor from `~/.aws/mfa-seed` (mode 600; in real life it is in a phone), because the check needs a code. The check reads the seed as `learner`, accepts only base32, and gives it to `oathtool` through stdin. All names are fixed by the README.
**How "nobody else" is tried:** the check's own user may call `sts:AssumeRole` on everything and gives a right code of a device of its own; so only the role's own rule can refuse it. Without that, the
refusal would prove nothing. A role that trusts the whole account fails here; the README asks for this one user by name. A second user beside `reader` can't be tried, because the check has no keys of the learner's users: for that it reads the trust policy. The counterpart, at the same moment: the same user takes on a role that the check made with the same condition for MFA. For both tries it uses one session from `sts get-session-token` with its device and code, so one code is enough. If that fails, the test itself didn't work.
**The code.** Floci takes a code of the step before, now or after, but only one that is later than the last one used, and every right code sent to STS is used up, also when the role then refuses [spike: the same code again is refused, by a role and by `get-session-token`]. One exception: the code that switched the device on is taken once more (2 of 2 tries), so no line expects a refusal there. So the check tries the code of now; if it was already used, it
waits for the next step (30 s at most) and tries once more. It never sends the next step's code early, or the learner's own next code would be refused. With the code it gets **one** session from `sts get-session-token`, takes on
`deployer` with that, and keeps it for all its lines: the profile would ask on a terminal, and a check has none. (`sts assume-role --token-code` isn't used: with a wrong code Floci says the same there as when the role refuses [step 3].) A refused code has its own message and is never reported as "the role refuses you".

**6.2, setup** leaves `office` and `visitor` ready, each in a group of its own. The task names them by group, not by address (D86).
Must fail: app started by hand over SSH (the check's own machine doesn't answer); SSH from `0.0.0.0/0`, or from the whole network; 8080 closed; the setup's word written
into the user data is fine, a key isn't. Must pass: one rule or several; the group named by id or by name, or `office`'s own private address (`/32`). Every "closed" has a
counterpart on the same machine that is open at the same moment.

**6.3, setup:** versions on, all files uploaded, versions suspended, then one file deleted. So its old version is still there, behind a delete marker; a file deleted before versions were ever on
couldn't be brought back, and the tutorial says so. Setup itself proves that a stranger gets a file of the open bucket, and stops if not; the check claims only "refused now".
Must fail: versions still suspended; the file made anew with other content; the key moved from the settings into the user data; a role that reads the whole bucket; **no role attached at all**; the bucket private
only because its file is gone. Must pass: block public access, or no public policy and the block for the account; copying the old version or removing the
delete marker. The link goes into `~/link.txt` and must still be good for **at least 30 minutes** when Check is clicked; the README asks for 12 hours, and an ended link gets its own message, not "wrong". The check opens only a link that starts with `http://localhost:4566/`, with `--proto '=http'` and no redirects: the file is the learner's, and `curl` runs as root. That a
link really *ends* is shown with a short one of the check's own: a link of 6 s gave the file, and then 403, while a new one still worked (3 of 3) [spike].

**6.4, the accident.** The lost table is `vouchers`, a table of its own that the shop doesn't use: `orders.product_id` points to `products`, so with either of these the foreign key would have to come back too, and 2.8 has
taught that already. No other table points to `vouchers`, so there is no foreign key to bring back; its primary key (`code`) must be back. The parts:
- `~/shop/vouchers.sql`: makes and fills the table with codes that setup draws at random. The learner loads it into the new database, **after** the shop's first start: Flyway refuses a database that has tables but no history of its own. So the file stops with a clear message if the table `products` isn't there. It also writes the time of loading
  into the table's comment. Setup keeps the right rows in a file for root only, and the check compares with that.
- `~/friday.sh` (run by the learner after the snapshot): stops with a clear message, and changes nothing, unless the shop's tables and `vouchers` are there **and** the snapshot `before-friday` is ready **and** younger than the loading of `vouchers`: an older one has no vouchers, and after the accident nothing could bring them back. Then it adds three orders and
  drops `vouchers`, deletes `vouchers.sql` (otherwise loading it again would be the easy way around the snapshot), and notes the orders' ids in a file for root only. A second run says that Friday is over.
- **The login:** the README fixes the database's identifier, name and user, and setup writes them with a random password into `~/shop/db.env` (mode 600). The learner makes the database with them; `friday.sh` and the check log in with them. Both read the file as data and check each value; never `source`, which would run what is in it. A login
  that fails gets its own message.
- **If it never ran**, the lines about the accident fail with "Friday hasn't happened yet: run ~/friday.sh after your snapshot"; the other lines are judged as usual.

Must fail: shop still on its built-in database (the order is gone with the server); the whole database put back or replaced by the copy (Friday's orders lost); rows of `vouchers` missing or changed; `vouchers` back without its key. Must pass: `pg_dump` from
the restored copy (version 17; the VM's own is too old, see step 6); `INSERT … SELECT` with the key made by hand. A learner who kept a copy of the file and loads it again passes too: the result is the same, and the check can't tell. The learner restores into a second database first, as on AWS: a snapshot never overwrites.
**Deletion:** the protection works for single databases [spike]. The check tries to delete only its own restored copy, with the protection on, and reads the setting of the learner's database: nothing in a check may destroy the learner's work.

**6.5** Must fail: both machines in one zone; machines without the group (the one taken away doesn't come back); version 2 only on new machines; something made with `aws` and not in the
code; `ignore_changes` on the template. Must pass: files or modules, `count` or `for_each`, an instance refresh or a group made new. The state is a local
file here; the README says why that is wrong at work, and points to 9.1.
**An empty plan doesn't show the last two.** So the check also (i) lists the machines, balancers, target groups, templates, security groups, subnets and Auto Scaling groups of the lab's network and compares their ids with the
state (not counted: what AWS makes by itself, the machines of an Auto Scaling group in the state, the tutorial's network); and (ii) plans the code once against an **empty** state, only as a plan, and compares the template's image and user
data in it with the template that the machines really use. That shows what the code says, whatever `ignore_changes` hides. The user data must be known in the plan, so the README asks to write names in it, not ids that exist only after `apply`; if it
isn't known, the line fails with that reason.
**Requests that fail** [spike]. One machine taken away: of about 100 requests 3 or 4 got no answer within 2 s, sometimes one got a 502, and the new machine served after 17 to 19 s (6 of 6, also when its container was killed). So the check allows
that: at least 90 of 100 answered. **Version 2 is another case:** Floci's instance refresh replaces all machines at once, and 90 of 204 requests got a 503 (2.8.0, 2027-01-01: also all at once, 37 or 38 of about 284, 10 s without the page, 3 of 3). On AWS it goes one by one. So no line demands an answer *during* version 2, and
the README says that this is different in the real cloud.

**6.6** Must fail: an address in use released; the snapshot named `keep-until-audit` deleted; only one region looked at. **Setup writes the right answers and all ids, used and unused, to a file for root only**: after the
clean-up the check couldn't count them any more. "In use" is what the learner
can see: named in the file `~/inventory.md`, or attached to a server from there.

**6.7** Must fail: `roles/editor`; the role on the project, not on the bucket; `allUsers` **on the bucket**. Must pass: `allUsers` as `roles/run.invoker` on the Cloud
Run service: that is how a public web page is made on Google Cloud (here it is only written down). An unknown role gives nothing in floci-gcp [web], so the check has a control: its own
service account with the right role must be let in.
**What floci-gcp doesn't guard** [spike]. (1) *Anybody* can ask it for a token of any service account, without logging in: a stranger got one for `deployer`. (2) `public_access_prevention = "enforced"` is stored but not enforced: `allUsers` could still be
put on such a bucket, and then a stranger read it. (3) **Outside buckets a request without a token, or with a made-up one, may do everything** [2b]: read and *set* the project's rules, make keys, read Cloud Run. The token of an account without rights is refused (403) there, too. **No check line rests on any of them, and the README names them**: "a stranger is refused" means a request without a token, or with a made-up one, on a bucket without `allUsers`.
**A replaced bucket policy:** after a request had replaced a bucket's whole policy, `deployer` itself was refused there (403 on reading the bucket), and `tofu destroy` failed (2 of 2). Why [floci-gcp's source; a right solution with a whole policy passes]: its `roles/owner` has no right in
buckets; a new bucket gets a rule for `deployer` instead, and that one goes with the old policy. So 6.7's setup also gives `deployer` `roles/storage.admin` in the project. For the same reason `roles/editor` changes nothing in buckets there: the check has to find it in the project's rules.
**So that the provider talks only to floci-gcp** [spike]: `GOOGLE_STORAGE_CUSTOM_ENDPOINT` (`…/storage/v1/`), `GOOGLE_IAM_BETA_CUSTOM_ENDPOINT` (`…/v1/`), `GOOGLE_COMPUTE_CUSTOM_ENDPOINT` (`…/compute/v1/`) and `GOOGLE_CLOUD_RUN_V2_CUSTOM_ENDPOINT` (`…/v2/`)
in the environment. `iam_custom_endpoint` in the code doesn't move service accounts: the provider still called the real `iam.googleapis.com`; and a bucket asks Compute Engine for the project's name. It also looked for
`openidconnect.googleapis.com`. dnsmasq answers all these names with 127.0.0.1 (D91); the lab's own test looks with `tcpdump` for any other. floci-gcp needs `FLOCI_GCP_SERVICES_IAM_AUTHORIZATION_MODE=enforce` and
`FLOCI_GCP_SERVICES_IAM_BOOTSTRAP_ADMIN_MEMBER` (`deployer`, whose token OpenTofu uses). That one is only about buckets: `devlab_gcp_start` also makes `deployer` and gives it `roles/owner` in the project. Cloud Run's address (`….run.localhost.floci.io:4588`) needs the VM's resolver, as the balancers' names do.

**6.8, the faults:** (1) a typing error in the user data of the newest template: new machines don't start the app; (2) the target group sends to the wrong
port; (3) the role lost the right to the settings' new place; (4) SSH was opened to the world by hand, so the code doesn't say so: `plan` shows it; (5) the
key that did it, of a user `helper`, is still active. The path of the health check isn't a fault: with no healthy target an ALB sends to all, on AWS too.
**What the given code needs for this:** the security group has its rules as `ingress` blocks inside it: with rules as resources of their own, OpenTofu wouldn't show a rule made by hand. (The provider's page
recommends the other form [web]; the README says why it is so here.) The target group's port can't be changed, only made new [web], while the balancer still uses the old group. So it has `name_prefix`
(6 characters at most) instead of `name`, and `create_before_destroy`. 6.5's reference code is the same.

**6.8** Must fail: each of the five faults alone; servers or targets repaired by hand (the new server doesn't come); the role repaired by hand: the policy changed (the plan isn't empty), or a second policy, an attached one, a policy of the bucket, or a role or instance profile made by hand (the plan is empty, the comparison with the code isn't); the text written into the user data; the settings copied back to their old place; the target group's port without the rule for it, or this port open for everybody; SSH in the code for the world, for a wider network, for a group, over IPv6 or by a range of ports; a role that reads the whole bucket, or writes, deletes or lists, or may do anything else, also what the check doesn't try; the bucket opened to a
stranger; a new key for `helper`. Must pass: the key deleted or inactive, or the user deleted; no rule for SSH at all; the role for `shop-window/*` or only the one file, inline, as a managed policy, as a second policy, or as a policy of the bucket, all in the code; the app moved to the target group's port instead of the other way round, with its rule; rules as resources of their own, or in a second group with a range of ports; other names; all of it in a module; more things of the learner's own in the code; what was made by hand, adopted as the check's reason says; no postmortem.

### Time of a solved check (estimates; the plan is updated with measured numbers)
| Lab | Seconds | Lab | Seconds |
|---|---|---|---|
| 6.1 | **about 75 measured** (69 to 80 for a right solution, up to 91 for a wrong one; each call of `aws` takes about a second), also just after the learner used a code; 83 to 96 when it first cleans up after a killed check | 6.5 | **28 to 40 measured** (the first runs of a right solution) |
| 6.2 | **about 25 measured** (18 to 31 for a right solution, up to 70 when an app doesn't answer) | 6.6 | 25 |
| 6.3 | **about 40 measured** (34 to 43 for a right solution, up to 58 for a wrong one) | 6.7 | 45 |
| 6.4 | 120 | 6.8 | **40 to 60 measured** (63 to 70 in the first runs; the 9 lines after the first review) |

Auto Scaling looks every 10 s, and health checks run every 5 s at the fastest [web], so a new machine should serve after about 30 s; the limit is 90. Measured: 17 to 19 s, 22 s at most for the first two. Other parts [spike]: a machine answers 3 s after its start; database 4 s, snapshot 1.5 s,
restore 5 s; the shop on a machine 13 to 19 s; `plan` 2.7 s, `apply` of 19 resources 73 s (why so long is open), `destroy` 8 s; on Google `apply` 26 s, `plan` 3 s. `aws … wait` looks only every 15 s, so the helpers wait by themselves.

### Hints and tutorials
Three hints each: where to look; which command shows it; nearly the whole answer without the values. Tutorials work in a "tea shop" of their own (own buckets, own network), so the task
stays untouched. Each ends with "What is different in the real cloud", and, if it fits, the optional extra of D89.

| Lab | Tutorial |
|---|---|
| 6.1 | What an account is; root; user, group, role, policy; reading a policy line by line; "not allowed" against "forbidden"; taking on a role; keys and why they leak; a second factor, with `oathtool` in the place of a phone; a budget alert for a real account (reading) |
| 6.2 | Region and zone; image, type, template; user data and its log; the metadata address; security groups: only "allow", and answers always get back |
| 6.3 | Buckets aren't folders; four ways a bucket gets public; versions and the delete marker; links with an end; a role instead of a key |
| 6.4 | What "managed" does for you and what not; snapshot, restore, new address; point in time; Multi-AZ (reading) |
| 6.5 | OpenTofu in two cards; a drawing of the network; groups that name groups; the ALB and its target group; an Auto Scaling group; reading a plan before you say yes; private subnets and NAT (reading) |
| 6.6 | What costs money while it sleeps; tags; looking into every region; a budget alert (reading) |
| 6.7 | The table AWS ↔ Google Cloud; project, service account, role; Cloud Run |
| 6.8 | Short: from the outside to the inside: balancer, target, machine, log, right |

## Files
- create: `labs/06-cloud/6.1-who-may-do-what/` … `6.8-shop-window-down/`
- create: `vms/cloud.yaml`, `vms/cloud-cloud-init.yaml`
- create: `vm-lib/cloud.sh` — pins, install, `ami-devlab`, start and reset of Floci and floci-gcp with a lab's settings, self-test; check helpers
- change (step 2a): `vm-lib/tofu.sh` — more than one provider (`DEVLAB_TOFU_PROVIDERS`, default `kubernetes`, so `cap` stays as it is; `cloud.sh` sets it before it sources this file). Each provider gets its pins and its form: zip (`kubernetes`) or unpacked (`aws`, `google`), where one SHA-256 over all unpacked files is pinned too, because the zip is gone after the install (it is OpenTofu's own checksum h1, in hex). Self-test for each
- change: `labs/course.yaml` (`id: 6`, `dir: 06-cloud`, `{ en: "AWS & GCP", uz: "AWS va GCP" }`, between 5 and 7; in step 3)
- change: `.github/scripts/labs-e2e-modules.py` — owner 6 for `cloud.sh`, `vms/cloud*.yaml`; 6 added to `tofu.sh` and `sectools.sh`; its self-test expects `["9"]` for
  `tofu.sh`, also after step 2a, because only modules in `course.yaml` are chosen; step 3 changes that line to `["6", "9"]`
- change: `project.md`, `docs/plans/roadmap.md` (this PR); `README.md`, `docs/releases/v0.9.0.md` (step 11)
- no Java, no UI: ids may have gaps or not, and the map takes any module (D68)

Helpers in `cloud.sh` (signatures only):
```
devlab_cloud_provision                       # cloud-init: everything into `clean`
devlab_cloud_start [setting=value ...]       # an empty Floci with this lab's settings; waits until it answers
devlab_gcp_start <project> [setting=value ...]   # an empty floci-gcp, with the owner deployer@<project>
devlab_cloud_reset                           # nothing runs, no data, no ~/.aws, no ~/.google
devlab_cloud_root <aws arguments>            # as the account's root, for setups and checks
devlab_cloud_login <profile> <expected ARN>  # reads the learner's keys and compares get-caller-identity; why not: $DEVLAB_CLOUD_WHY
devlab_cloud_session <name> <expected ARN> <key id> <secret> [token]   # the same with other keys, e.g. a role's
devlab_cloud_as <profile or name> <aws arguments>       # with the keys of the two above; 2 without them
devlab_cloud_refused <profile or name> <aws arguments>  # 0 refused, 1 allowed, 2 the test itself didn't work
devlab_cloud_http <curl arguments>           # a stranger's status code
devlab_cloud_enforced                        # D86's control: 0 works, 1 the test itself doesn't work (10 s)
devlab_cloud_from <instance> <command> [seconds]   # runs inside a machine, without the root's keys
devlab_cloud_port <instance> <address> <port>      # from inside a machine: 0 open, 1 closed, 2 the test itself didn't work
devlab_cloud_address / _machines_ok <number> / _sql   # where a machine answers; all run where AWS says; one query
devlab_gcp_api / devlab_gcp_token            # a request to floci-gcp; a service account's token
devlab_cloud_code <file> <seconds> <limits> <settings> <command>   # OpenTofu on the learner's code, as learner; + _copy _ours _errors _changes _back
devlab_cloud_line / _later / _end            # a check's lines, when something can stay unknown
devlab_cloud_check_back [iam] [s3] [ec2] [rds]   # takes back what is named devlab-check-… or tagged devlab-check
devlab_cloud_with_network <text>             # 6.8's setup: the finished shop window, from code in ~/shop-window; + _window_tofu <arguments>, _window_shows <text>
```

## Steps (one PR each, in order)
1. **This plan, project.md, roadmap.md** (architect). *Done when:* the docs PR is merged.
2. Two PRs, after the spike (2026-12-27, no PR of its own):
   - **2a. The providers in `tofu.sh` and the owners in `labs-e2e-modules.py`** (lab-author; security-reviewer: a CI script, pinned downloads), nothing else. That script is shared, so **CI runs all modules**, once, for a small change. *Done when:* all are green, and `cap`'s
     files are the same as before.
   - **2b. The VM `cloud`** (lab-author; security-reviewer: downloads, Docker socket, ports). `vms/cloud*.yaml`, `cloud.sh`. Module 6 has no lab until step 3, so CI tests nothing of it, and the PR says so. Done, with the numbers under "The VM `cloud`" and:
     - **Signatures.** Floci: cosign 3.1.7 says yes for `release.yml@refs/tags/2.7.0`, no for another tag. floci-gcp isn't signed: trusted on first use, said at the pin. Bump of 2026-12-31: yes for 2.8.0 with `refs/tags/2.8.0`, no with `2.7.0`; the registry lists no signature for floci-gcp 0.17.0.
     - **Start and reset:** Floci 2.8 s with everything of the lab before removed, floci-gcp 2.6 s. After `kill -9` at four moments of a start the next one was good.
     - **Restart of the VM.** Filter off: machine, balancer, database and the role's rights are back after 17 s (2 of 2). Filter on: addresses right, `office` in, `visitor` out (3 of 3, and 3 of 3 restarts of Docker alone). Once in about 13 restarts all machines came back `stopped`: Floci, ended politely, writes that down. Now a unit kills it before Docker stops: 19 of 19 (that alone could be luck; the journal shows the order).
     - **Repairs:** a missing AWS CLI, a changed provider, missing images: 11 to 25 s, names closed all the time, also after a kill. A changed file is refused.
     - **Offline** after the first boot: the whole self-test, 54 s.
     - **Addresses:** the network is 10.250.60.0/24 (Windows' Default Switch takes 172.16–31, and a /24 there could hide the way to the host); machines get .128 and up; the emulators' .2 and .3 were never taken.
     - **To the outside:** ten minutes with both emulators, a machine, a balancer, a database and a Cloud Run service up: only Ubuntu's own services (apt, firmware list, clock) asked anything.
     - Still open: arm64 (never run), and `devlab start` with a lab of this VM (step 3).

   **The spike's questions:**

   | | Question | If the answer is bad |
   |---|---|---|
   | a | **IAM.** With the three switches on: is a user without rights refused in S3, EC2, IAM, RDS, ELB, Auto Scaling? Do `Allow`, `Deny`, a prefix, a role that is taken on, and a machine's role work? Is a wrong secret with a right key refused? Which keys does a machine without a role see, in its environment and at the metadata address? Which actions that the labs use are unknown to Floci, and so allowed? | An unknown action: no lab checks its refusal. S3 or roles not enforced: **stop, plan B** |
   | b | **Machines.** Does `run-instances` with `ami-devlab` from a *local* image work offline? Does user data run, once, with its log? Metadata v2 and the role's keys? Does a change by hand inside survive a stop and start? | No local image: a registry on the VM's loopback (as D37). No user data: **stop, plan B** |
   | c | **MFA.** Can a virtual device be switched on with `oathtool`, and does a rule with `aws:MultiFactorAuthPresent` refuse without it? Expected: yes, and a code that was used is refused; does the check's way (6.1, "The code") work right after the learner's? | Reading only; 6.1 loses those lines |
   | d | **S3.** Public at first and then refused; is a new public policy refused; versions on, suspended, file deleted: is the old version still there, and can it come back? Does a link stop working after its time? | The line for the link says "as written" |
   | e | **Packet filter.** With it on: SSH from one machine and not from another; port 8080 from the VM's terminal, and at which address? **Does the ALB still reach its machines** if their group allows only the ALB's group? Does Floci need more rights for it (`NET_ADMIN`, a kernel module)? | Doesn't filter: 6.2 loses its main point; **stop, plan B**. The ALB: the plan already has the filter off in 6.5 and 6.8; a good answer makes those lines real tests |
   | f | **ALB and Auto Scaling.** Seconds from `terminate-instances` until a new machine serves (also when its container is only killed); requests that fail meanwhile; two zones; instance refresh to version 2; does the ALB stop sending to a dead target? | Over 90 s: a longer limit within D80. Killed container isn't seen: the check uses `terminate-instances` |
   | g | **Offline.** After the first boot, the internet cut: everything of (a) to (f), RDS, and **disks**: make, attach, delete. Do the three helper images prepared in `clean` suffice, or does Floci pull or build something more? Do the balancers' names resolve? | An image that can't be pinned: built or tagged by us under the name Floci looks for |
   | h | **Memory, disk, time.** `tofu plan` and `apply` of 6.5's code with the `aws` provider: seconds, memory at the lowest moment. From the unpacked mirror: does `init` link instead of copying, and how big is `.terraform`? First boot: seconds, bytes, disk | Under 400 MB free: 4 GB. `init` copies: `TF_PLUGIN_CACHE_DIR`. Plan over 40 s: smaller code, `-parallelism` |
   | i | **Restart.** VM restarted, and Docker killed: are account, buckets, machines, ALB and database back? Restore of `clean`, reset on a used VM: seconds; are all containers, networks and volumes of the old lab gone? | A unit starts the machines again; if that fails, the README of the lab says "Reset after a restart" |
   | j | **RDS.** PostgreSQL 17 by a setting; seconds to create, to snapshot, to restore; the shop on a machine reaches it, by which name; deletion protection of an *instance* (it is in the source [review]) | Over 60 s each: the check restores only once. No protection: that line goes, reading instead |
   | k | **OpenTofu.** With `AWS_ENDPOINT_URL` and no endpoints in the code: `apply`, then is the second `plan` **empty**, three times? `destroy` leaves nothing? Which settings (`skip_…`, path style) are needed? Does `plan` show an SSH rule made by hand (`ingress` blocks)? Does a new port of the target group go through (`create_before_destroy`)? A plan against an empty state: is the user data in it? The same for `google` against 4588 | A plan that is never empty: another resource for it, or a documented `ignore_changes` in the given code. `google` can't: 6.7 with `curl` |
   | l | **Outside world.** `ss -ltn` with machines, a balancer and a database running: is anything open that isn't on 127.0.0.1? Does Floci connect or ask a DNS name anywhere (`tcpdump` for ten minutes)? cosign for the image; PGP for the AWS CLI | A port open to the outside: a drop rule before Docker's (as D59). Telemetry: blocked |
   | m | **Google.** Cloud Run from a local image, offline; its address from the VM; a service account's token: 200 and 403 as in 6.7; the bucket for strangers | Cloud Run needs a registry: ours on the loopback. IAM doesn't hold: 6.7 without the 403 lines is worthless, so 6.7 is dropped and the module named "AWS" (owner is told) |

   **Answers** (2026-12-27, VM `spike-cloud`, amd64; the 2b PR builds the real VM from them). **No stop condition is met.**

   | | Answer | Consequence |
   |---|---|---|
   | a | Yes. `Allow`, `Deny`, prefix, taken-on roles and a machine's role work; a wrong secret is refused; 133 actions tried without rights: 132 refused, and `sts get-session-token` allowed, as on AWS (`s3control put-public-access-block` gave no clear answer at first, because of the address 127.0.0.1; on `localhost` it was refused 3 of 3, while an admin was let in). A machine without a role: metadata 404, but the root's `test` keys in its environment | D86; the checks avoid `~/.aws/cli/cache` |
   | b | Yes, from a local image, offline: answers after 3 s; user data once, with its log; IMDSv2; files survive a stop and start, running programs don't | `/etc/rc.local` and `STOPSIGNAL SIGKILL` in the image (D85) |
   | c | Yes: role without a code refused, with one allowed, the same code again refused; one session with MFA takes on both roles. Two rounds, and three in a second run | 6.1 stays. The code that switched the device on is accepted once more |
   | d | Yes, all of it; a link really ends | The line for the link is a real test |
   | e | Filters, with Docker's normal rights: SSH from `office` open, from `visitor` closed, 8080 open to both; changed rules work at once (kept-open connections go on). The ALB is shut out by a rule for its group | On in 6.2 and 6.3 only; public address, `CONTAINER_IPS_ROUTABLE` (D86) |
   | f | A new machine serves after 17–19 s, also when the container was killed; 3–5 of ~100 requests fail; two zones. Instance refresh works but not one by one: 90 of 204 requests got 503 | 6.5, "Requests that fail" |
   | g | Yes, with both helper images prepared. **Disks not:** Floci pulls `alpine:3.21` and the command runs into its time limit. With `FLOCI_SERVICES_EC2_VOLUME_BLOCK_DEVICES=false` making, attaching, detaching, snapshots and deleting work, but the machine sees no disk | That setting, always; 6.6 needs no more, and its README says so. Names: D91 |
   | h | At least 1.8 GB free; `init` links (0.5 s, 28 KB) | 3 GB stay (D83). First boot as a whole: not measured |
   | i | Filter off, image with `/etc/rc.local`: all back, 1 restart of the VM and 3 of Docker. Without `/etc/rc.local`, 1 of Docker: app gone, balancer 502. **Filter on: no**, 4 of 4 restarts of Docker gave a wrong address of at least one machine, and some stayed stopped (VM restart not tried). **Mended in step 2b:** 19 of 19 restarts of the VM, 3 of 3 of Docker | No Reset needed; the checks look first |
   | j | PostgreSQL 17.12; 4 s, 1.5 s, 5 s; reached at Floci's address, port 7001; protection of an instance works | 6.4 stays |
   | k | 19 resources with only `AWS_ENDPOINT_URL` and keys, no `skip_…`; the second plan is empty (3 of 3); a rule made by hand is shown; the new port goes through; `destroy` leaves no containers. The plan against an empty state wasn't looked at | Step 7 tries that. `google`: 6.7 |
   | l | Nothing open but the VM's SSH; no connection of Floci to the outside in ten minutes (floci-gcp not looked at). PGP of the AWS CLI good; cosign for the images not done | Open points of step 2b |
   | m | Yes: Cloud Run from a local image, offline, version 2 after 15 s; the service account gets 200, 403, 403, a stranger 403 (3 of 3); plan empty (3 of 3). Two gaps in the rights | 6.7, "What floci-gcp doesn't guard" |

   Not tried at all: arm64; restore to a point in time (by Floci's documents only the newest state).

   **Order:** a, b, e, g first: each of them can stop the plan. **Plan B** is MiniStack with the same questions, one day at most. If that fails too: no labs on fakes. The
   module shrinks to what works (6.1, 6.3, 6.4, 6.6 need no packet filter), and the owner is told before more is built.
3. **Lab 6.1** and `course.yaml`; the first run of the Module 6 job (security-reviewer: keys, the controls of D86, "The learner's keys in a check" of D90, the seed).
   Results (2026-12-27, amd64): setup 11 s, `solve.sh` 13 s; 40 wrong solutions fail their own lines and no other, 9 other right ones pass; killed at 12, 32 and 50 s, as a group and alone, and at 65 s as a group, the next check passes and leaves nothing; offline it passes.
     - **The switches of D86:** rights off, or signatures off: all 13 lines that try something fail with "the test itself didn't work". `FLOCI_SERVICES_S3_ENFORCE_AUTH` off changes nothing that can be seen while the other two are on (stranger 403, unknown key and wrong secret refused), so the check passes, rightly. The packet filter isn't used here.
     - "Without a code" and "nobody else" count only when `reader` gets the role with a code; otherwise a role that refuses everybody would pass.
     - For 6.3: a new bucket in Floci has Block Public Access on, as on AWS. Setup has to take it away before it can open the bucket.
     - **With the app:** `devlab start` with a new VM 533 s (first boot with its self-test, snapshot, setup; before the fixes of the reviews in `cloud.sh`, all the rest with them), `devlab reset` 42 to 62 s. Check fails after both, and passes after `solve.sh` (75 s).
     - **The whole self-test** with `FLOCI_SERVICES_EC2_VPC_NETWORKS_ENABLED=false`: passes, 57 s. In 172.16.0.0/12 there is only Docker's own bridge, looked at every second. `devlab_cloud_listen_ok` names and removes what is published on all addresses, TCP and UDP, and fails when `docker ps`, `docker info` or `ss` fail, with and without `pipefail`.
     - **After a restart of the VM** the check passes at once (76 s). `multipass restart` has a race of its own, seen 2 times: it asks the old SSH server, while the VM still shuts down. Then it either says "failed to obtain exit status" or comes back before the VM is up. So a test waits for a new boot id. (The second is certain from Multipass's log, the first is what its log suggests; no error of the disk is in it.)
4. **Lab 6.2.**
   Results (2026-12-27 and 28, amd64): setup about 20 s, `solve.sh` 11 to 15 s; setup killed at 3, 8 and 14 s works again; offline, setup, `solve.sh` and check pass.
     - **The series after the reviews,** on the new image catalog and the rebuilt base: 62 of 62 wrong solutions fail with their own reasons, 15 of 15 right ones pass; killed at 3, 8 and 14 s, as a group and alone, the next check passes and leaves nothing; no secret in `ps`, the journal or the output; when AWS doesn't answer (8 places, 2 ways) no line that depends on it passes; Docker stopped, killed, or started again, and a crash of the computer: the solved lab passes afterwards. After it only one reason was added (a `web-1` in which no user data ran); the cases that can reach it ran again. The second reviews brought small changes (a secret in damaged base64 is seen, only addresses of the lab's network are asked, harder time limits): 10 cases, two of them new, two kills, stopped servers, the self-test and 6.1 ran again with them. `DisableApiTermination` isn't enforced by Floci, so the check's own server always goes.
     - **How "closed" is told from "broken":** what no rule allows is silent (3 s), what a rule allows and no program serves refuses at once. "Closed for `visitor`" and "nothing else is open" count only when port 8080 of the same server is open from there at the same moment; otherwise the line is left out, and the lab can't pass.
     - **The filter switched off,** from setup on or later: all four lines about the network fail with "the test itself didn't work". Between `office` and `visitor` alone it isn't noticed when it is switched off later: the old machines keep their rules, only new ones have none. So each server that is tried is looked at, too.
     - **Tried and read:** from `office`, from `visitor` and from the VM, ports 22, 8080 and a random one; all other sources and ports are read in the rules of all groups of `web-1` and of the check's own server, and the message names the foreign rule. `office`'s own private address (`/32`) passes like its group.
     - **Is it the right server?** Docker's address has to be the one that AWS names (`devlab_cloud_machines_ok`), and the app has to say the same at this address as inside the server.
     - **User data is looked into layer by layer:** Floci takes gzip and base64 up to 5 deep, so a password in a script that is encoded twice would run. The check goes 6 deep, and what is deeper or bigger than 1 MB fails. **Accepted gap:** a secret that the script puts together by itself, or unpacks by itself.
     - **Addresses swap** when Docker or the VM restarts (each of them stays right in the API). So `ssh office` asks for the address each time; with a fixed one it led to another machine after the restart, without a word. 6.3 and later must not store a machine's address either.
     - `docker stop floci` stops all machines with it, and they stay stopped; the check says so.
     - **Not seen by the check:** whether `web-1` really came from the template. AWS tags such a machine with `aws:ec2launchtemplate:id`, Floci doesn't. So the check starts one from the template itself. Its disk has the tag `devlab-check`, too: with `DeleteOnTermination: false` in the template it stays behind, and is taken back by its tag.
     - **Different from AWS, and in the README:** a rule for a group counts there for the private addresses, here a machine answers only at the public one; the template's `SecurityGroups` (names) is ignored, the machine lands in `default`; an unknown key pair, image or a rule given twice is taken without a word (since 2.8.0 a second rule with an address is refused, one for a group still isn't).
5. **Lab 6.3.** (security-reviewer: the learner's link is opened by the check.)
   Results (2026-12-28 and 29, amd64): setup about 25 s, `solve.sh` 13 s.
     - **The series:** 81 of 81 wrong solutions fail with their own reasons, 24 of 24 right ones pass; killed at 3, 15 and 30 s, and between the public policy and the way back, the next check passes, leaves nothing, and the learner's own policy is back; no key and no signature of the link in `ps`, the journal or the output; when AWS doesn't answer (18 places, 2 ways) no line that depends on it passes; Floci or Docker stopped: the reason says so, and the solved lab passes afterwards; when AWS hangs from some call on (11 places), the check ends after 60 to 201 s, gives no reason that blames the learner, and passes only what was answered before; offline, setup, `solve.sh` and check pass.
     - **Found by it:** an empty answer to the role's question for the bucket's policy was taken as "the role may read it", and blamed the learner. An empty answer now says nothing.
     - **After the reviews** the changed check ran again: 40 cases, among them five new ones (a role that reads every `*.csv` passed before), kills and empty answers. With Floci frozen in the middle of a check, the line about the page blamed the learner. So AWS is asked again after the page, and once more before the server's groups get the blame. On that final `check.sh`: 10 cases, 12 freezes between second 20 and 30 (150 to 282 s) and AWS gone right after the page: every reason is the test itself, and the next check passes. The full series wasn't repeated on it. `devlab start`, `check`, a restart of the VM on the solved lab (it passes afterwards) and `reset` ran with it, too.
     - **A "Deny" for everybody on deleting versions** keeps the check from cleaning up: that check still passes, with an INFO, and the next one names the "Deny".
   Decided, for the owner's review:
     - **No server runs at the start.** The price page is switched off in the evening and started from the template `price-page` every morning. So only the template counts, and no old server with the old key is left to explain. Setup starts one server itself, to prove that the page works with the old key, and removes it.
     - **The page is 20 lines of bash** (`socat`, one process per visitor) in the user data. With the key it uses `curl --aws-sigv4`, with the role `s3get` from the image.
     - **A page without a role proves nothing:** Floci gives such a server the root's keys. The line about the page is left out then, and the lab can't pass.
     - **"No public policy again"** is tried only when the block is on; otherwise the check reads the settings and fails. A policy that would be taken after all is put back to what it was, also after a kill.
     - **An old public policy may stay behind the block.** What a stranger tries needn't hit what it opens (only with a certain header, only writing under `prices/`), so AWS is asked too whether the policy is public (`get-bucket-policy-status`). A public one passes only when `RestrictPublicBuckets` makes it count for nothing, and an INFO reminds of it. The account's own roles still get what it gives to everybody, on AWS (its user guide: only "public and cross-account access" is blocked) and in Floci (read in its source): with the old policy left as it is, the role reads the contracts, and the line about the role fails.
     - **What the role can't do** is tried with its own keys: read, write and delete at the top, under `contracts/` and (not read) under `prices/`; list `contracts/`; list IAM's users; read the bucket's policy; and put the public policy that the block has just refused the root. Without the right AWS names the role's policies as the reason, with it the block, and nothing changes in both cases. A text that is no policy can't be used for this: Floci 2.7.0 stores it as it is. Listing `prices/` is allowed, the lab doesn't need it. **Accepted gap:** other rights (other actions of S3, IAM or EC2) aren't tried.
     - **The link** may be made for 12 hours at most, not signed with the root's key, and has to be good for 30 minutes more.
     - **Whom the role trusts** is only read ("as written"): Floci gives a server its role's keys whatever the trust policy says.
     - **Keys are looked for in the template's default version and in the ten newest others**, because everybody who may read the template can read them all. In the others the old key may stay (version 1 has it): the check makes sure that it is dead, and that its user has no other active one. A key that the script gets from somewhere else isn't seen.
     - **The link** isn't believed: its date may be 5 minutes in the future at most (Floci takes any), and no name in it may have a `%`, or AWS would read a second date or time that the check doesn't see.
     - **`builder` may do everything with S3, EC2 and IAM.** The README says why that is too much at work.
6. **Lab 6.4.** (security-reviewer: `db.env` is read as data.)
   Written 2026-12-27; since 2026-12-29 it runs in a VM. Measured: setup 45 to 55 s, the solution 43 s, a check of the solution 27 to 33 s. Decided in the draft:
     - **`pg_dump` of this VM can't be used:** it is version 16, the emulator's PostgreSQL is always 17, and `pg_dump` refuses a newer server. So the way back is `\copy` with `psql` (rows into a file, the table with its key made by hand, rows in). That is also the lesson: a file of rows has no key. The tutorial shows the
       refusal. The must-pass case "`pg_dump` from the copy" runs with version 17 out of the container image.
     - **The shop has a server from the start** (`shop-1`, from the template `shop`), and it keeps its orders in memory. Setup starts a second one, orders there, and proves that `shop-1` doesn't know the order. The settings are in S3 (`acme-shop-settings/shop.env`), and every server reads them with its role when its shop starts. So the
       password never has to be in user data. A line of its own fails if it is there, in any version of the template, or if a stranger gets the settings out of S3.
     - **The check's order** needs a product of the check's own, `devlab-check-…`, which it writes into `acme-shop` by SQL. Only when `shop-1` shows this product is an order made there. So nothing is left in the memory of a server that uses another database, and no stock of the learner's changes. Product and order are deleted afterwards,
       or by the next check. Friday's three orders are compared by number, product, quantity, sum and time.
     - **The check never tries to delete the learner's database** (decided 2026-12-27 on the owner's behalf, before the first review; the first draft tried it, with a snapshot as a net). It protects its own restored copy and tries to delete that: the control. Of `acme-shop` it reads `DeletionProtection`, asked at that moment. The line
       passes only with both, and says so: "acme-shop is protected: the cloud refuses to delete such a database". Without the snapshot there is no copy, and the line is left out.
     - **What the check changes in the learner's database:** its own product and the order of it, nothing else. Its new server starts only when the shop's tables are there: the first shop makes them, and that has to be the learner's.
     - **`friday.sh`** is a small file in the home that starts root's script with `sudo`. It writes its plan first (three orders with times of their own), and then does orders and `drop table` in one transaction. So after a kill the second run knows whether the first one came through. It waits for a running check,
       and for what a killed run has left behind: its `psql` (a lock that it has inherited) and its transaction (a lock in the database). The plan of a killed run is used again.
     - **After Friday without a good snapshot:** if `acme-shop` doesn't have the vouchers either, the check says that only Reset helps, unless another copy has them. A `before-friday` of another database isn't restored: it proves nothing about this one.
     - **The security group:** the only source may be the group `shop-web`, on 5432. A rule only for the port that the emulator has given (7001 on) fails with a reason of its own: on AWS it would let nobody in. An address, another group, and `PubliclyAccessible` fail, and so does a database that is (also) in the group `default`: the task asks for a group of its own. So does the learner's own laptop: on AWS it couldn't get in that way
       either. And a new server from the template has to be in the group `shop-web`: without it the shop works here and would wait for ever on AWS.
     - **Passwords and keys in user data:** looked for in every version of the template and in `shop-1`'s own user data, which can be another one. The patterns for AWS keys are those of 6.3. For a stranger only 403 is good: a 404 means that the bucket or the file is gone, or that strangers may look around.
     - **`look`** (user data, layer by layer) is now in three labs: 6.2, 6.3 and 6.4. It stays there: moving it would change three checks that are proved.
     - **`builder`** has only `GetObject`, `PutObject`, `DeleteObject` and `ListBucket` on the settings bucket, so he can't open it to the world by a policy.
     - **Point-in-time restore** is in the emulator, but it gives a copy of now, whatever time is asked for (read in its source). The README and the tutorial say so, and the task needs the snapshot.
     - **Limits for what comes back from the database:** 10 MB in a file and 256 MB of memory for `psql`, and at most 1000 vouchers and ten orders: the tables are the learner's.
     - **`skip-final-snapshot`:** Floci makes no final snapshot, whatever is asked for. The README and the tutorial say so.
     - **MySQL and MariaDB** [measured]: for them Floci pulls `mysql:8.0` and `mariadb:11.2` from Docker Hub, by tag. Accepted: they are official images, only a learner who asks for them gets them, and the README says so.
     - **A copy that is left** costs money on AWS. The check says so (INFO), and passes.
     - **Not seen by the check:** `not null` and the types of the columns (the content counts, and the key); whether the rows came out of the snapshot or out of a file that the learner has kept; whether the old server is gone, unless it is still called `shop-1`; a password that a script in the user data puts together by itself.
7. **Lab 6.5.**
   (security-reviewer: the check runs OpenTofu on code that the learner has written.)
   Draft of 2026-12-27. Setup, solution and check ran in a VM for the first time on 2026-12-29, without a mistake; a check takes 28 to 40 s. The long series (81 wrong and right solutions, kills, an AWS that doesn't answer or hangs, no internet, a restart) ran on 2026-12-30.
   Found by it, and measured:
     - **Old servers of the group:** after the emulator or Docker was stopped, the group starts new servers, and its old ones stay in the list as `stopped` for good. The check called them "made by hand". Now it leaves out a server that is stopped, in no group, and has the tag `aws:autoscaling:groupName` of a group in this network. Not covered: when that group has another name since then, the line fails, and its advice (delete it) helps.
     - **A second `tofu apply` during an instance refresh** (about 20 s) that changes the template again fails: Floci has no `CancelInstanceRefresh`. Afterwards the plan is empty and the servers stay old for good; only `aws autoscaling start-instance-refresh` helps. Floci 2.8.0 has it (tried: three applies in a row, 3 s apart, end with new servers and an empty plan), so the texts about it are gone since the bump.
     - **Entries in a target group made by hand:** a new server often gets the address of the one that is gone, and Floci still sends visitors there through the old server's entry. So a new server seemed to work although the code sends to the wrong port. After it has taken a server away, the check (6.5 and 6.8) now also takes out the entries of all servers that are gone (`devlab_cloud_forget_targets`, no new call after 60 s, while the check waits for the new server), and only then an answer of a new server counts.
     - **Fewer servers than before:** from three to two, Floci left both servers in one zone in 2 of 5 tries (2.8.0: 2 of 6); AWS keeps the zones even. The check fails then, and rightly; its reason names this case, and `aws autoscaling start-instance-refresh` helped both times.
     - **An `aws_instance` with a launch template** is planned as new forever, because Floci doesn't say from which template it came. Only the README says so: such a server is wrong in this lab anyway.
   Decided, for review:
     - **How the learner's code runs:** always as `learner`, never as root, in a copy (`/var/cache/devlab/check-code`) that `learner` makes himself (20 MB at most, without `.terraform`). It is only planned, never applied, so no provisioner runs. A second file in the copy (`zz_devlab_check_override.tf`: the last one in the alphabet wins) sets the backend `local`, so the state is always
       the one in the folder; after `init` the check reads which backend is really used, as in 9.1, and stops when it is another one. No file may be bigger than 5 MB. What tofu says goes into files for root only; the page shows the titles of the errors, and nothing in them that is as long as a key.
     - **Different from 9.1:** each run is a scope of systemd (`devlab-check-tofu-….scope`) and not only `timeout`. That gives it a limit for the memory (1.5 GB; the VM has 3 and the emulator needs its part), and one name for all its processes, so what a killed check leaves is found without looking through `/proc`. 9.1 stays as it is.
     - **The network limit:** the scope lets tofu and its providers talk only to this VM and to the emulator's network (`IPAddressDeny=any`, `IPAddressAllow=…`). So an endpoint in the code that names a real cloud gets nothing, and a module from the internet can't be loaded: `init` ends after 20 s at most, and the reason says that only modules in the folder work.
     - **The scope is no wall:** it limits tofu and its providers and finds them again. Code that wants out of it gets out: `learner` may use docker and sudo, and the VM's resolver asks others.
     - **Setup doesn't trust the home, either:** it reads no login file of the learner's, and `learner` unpacks his folders himself, so a link in the home can't lead root's files elsewhere.
     - **Shared with 6.7 (and 6.8):** the running of the code, the copy, the look at the backend, tofu's titles, and the lines with "not tested yet" are in `cloud.sh` (`devlab_cloud_code…`, `devlab_cloud_line`, `_later`, `_end`), not in `tofu.sh`: a change there would make CI run other modules, too.
     - **Which network is meant:** each `aws_vpc` in the learner's state. So all names are free, and the tutorial's network never counts, because it has a state of its own. The price: when the copy, `tofu init` or `tofu show` doesn't work, there is no state, and everything else is left out.
       When only `tofu plan` doesn't work, the network is still looked at; left out are the template against the code and the rules made by hand, because both need a plan without a state. One mistake gives one reason.
     - **Also compared with the state:** route tables, and the internet gateways that they name. A launch template counts only when a group of the network uses it, by its id or by its name (Floci's answer then has only the name).
     - **Rules made by hand:** the story of this lab is about one. When a security group has no `ingress` in the code (or no `egress`), the provider takes over whatever is there, and the plan stays empty. So the check looks into the plan without a state: if the direction is "known after apply" there, no rule resource of the
       state names the group, and AWS shows rules, the line fails. The same happens when somebody takes the last block out of the code, and the reason says so.
     - **The balancer's name** is the only address that the check asks. `curl --resolve` ties it to 127.0.0.1, so the request stays in the VM whatever the name says.
     - **A line more than planned: the visitors' way in, "as written".** The balancer isn't internal, its subnets have a route to an internet gateway, and its group lets port 80 in and 8080 out. Floci needs none of this, so a network that no visitor could reach on AWS would pass. The rule for the way out is the usual trap:
       OpenTofu takes away the "everything may go out" that AWS gives a new group. The gateway has to be attached to the balancer's network: Floci makes a route to one that is attached to none, AWS refuses it.
     - **The balancer's type** has to be `application`, as the task says. Another one fails at the page, and the lines after it are left out.
     - **When a server that answers belongs to no group,** none is taken away: nobody would bring it back. The line fails and says so.
     - **The servers' group** may have exactly one kind of rule: tcp 8080 from the balancer's group. All ports for the balancer fail, too. Every server needs a group with that rule, and none may be in the group `default`: Floci shows no rule in it, on AWS everything in it may go to everything else in it. The check reads it after the new server has come, so a template that opens only new servers fails.
     - **A server of the tutorial that answers:** with only one listener on port 80, Floci sends the visitors of every balancer to it. The check looks first whether the server that answers is in the learner's network, and then at the version.
     - **The answers of the page:** twelve in a row from at least two servers in two zones, all `v2`, within 30 s. While one server is gone: at least 9 of 10, over 100 requests or more.
     - **Given:** `~/shop-window/main.tf` (provider and region) and `start.sh` (the user data). Fixed by the README: everything is in the folder, no values from the command line, only the provider `aws`, no ids in the user data.
     - **`builder`** may do everything with EC2, load balancers and Auto Scaling, and nothing else: no IAM.
     - **Setup's proof** is a plan of the tutorial's whole code, as `learner`: keys, provider and the way without the internet. It makes nothing in the cloud.
     - **`devlab_cloud_with_network` came with 6.8 (step 10), not here:** only 6.8 would use it, its code has more in it (a role, the settings' bucket, the text of setup), and a change of `cloud.sh` needs 6.1 to 6.4 again. The code to begin with is in 6.5's `solution/solve.sh`.
     - **`look`** isn't needed: this lab has no line about keys in user data.
     - **Longest possible check:** 125 s until the cloud answers, 10 s for the lock and the cleaning, 185 s for OpenTofu (six runs, each with 5 s to end), 55 s for the cloud's answers, 62 s for the page (30, and one more round), 97 s for the server, 40 s for the question whether the emulator is alive (5 s, eight times at most: once for each line that fails, for the missing plan, and before the last look at the servers),
       5 s for the cleaning at the end: about 580 s of 600. When `aws` hangs, the later parts are left out: 510 to 545 s. `jq` over the learner's state ends after 20 s, and then no other question about it is asked. One gap is left: all of this at its slowest, and the emulator stops just between saying that it is alive and the last question (65 s): about 610 s. Then the check has no result.
     - **The tutorial** lets the learner write one block himself (the second subnet); the rest is copied from `later/`.
     - **Not seen by the check:** listeners and templates in no use that were made by hand; a target group that was attached to the Auto Scaling group by hand (when the code doesn't name `target_group_arns`); a route by hand in a route table without `route` blocks, or in the main table, when its internet gateway is in the state;
       a rule by hand beside rules that are resources of their own (in the servers' group it is seen when it lets in more); where the balancer's rule for the way out leads to (any one that opens 8080 counts, also to a wrong address);
       an `import` block that was left in the code: the plan without a state then shows what is in the cloud and not only what the code says, so it can hide an `ignore_changes` or a rule made by hand; whether a page that is right comes from `start.sh` or was replaced by hand with the same content; HTTPS and private subnets.
     - **Seen wrongly:** a `dynamic "ingress"` over ids that are known only after `apply` looks like no block at all, so its rules can be called "made by hand". The README says it.
8. **Lab 6.6.**
   Results (2026-12-29, amd64): setup about 60 s, `solve.sh` 34 to 44 s, the check 6 s.
     - **The series:** all wrong solutions fail with their own reasons and all right ones pass (86 cases, and those of the last review); killed at 2 and 5 s, the next check passes and leaves nothing; when AWS gives no answer, an empty one, something that isn't the list, or hangs, no line that depends on it passes and nobody is blamed; `solve.sh` stopped halfway and setup killed at 5, 12 and 20 s work again; offline, setup, `solve.sh` and check pass; the solved lab passes after a restart of Docker and of the VM.
     - **Floci stopped and started again by hand** leaves its servers stopped: the reason has the command that starts them. Through a restart of the VM they come back by themselves.
     - **Found by the last review:** a bucket that was deleted and made again passed as "still there". Now the check asks for its `readme.txt`, too.
   Decided, for review:
     - **"In use" has one rule:** what `~/inventory.md` names, and what is attached to a server from there. All the rest is unused, also a server that runs. "Running and asked for" (the plan's first idea) is dropped: a learner can't see for sure that nobody asks. **"Forgotten" means:** it runs, and the inventory doesn't know it.
     - **The second region** is drawn from five at every setup, and the inventory only says that there is more than one. So the learner has to ask all 17. The check doesn't name it, nor an ID in it, before the learner has changed something there. The tutorial works in `eu-north-1`, which is never drawn.
     - **12 unused things, 9 used ones and 2 buckets.** Unused in `us-east-1`: a stopped server, its disk, a single disk, an address, a snapshot; in the second region: a running server, its two disks (the second one stays when the server goes), its address, a single disk, an address, a snapshot. A server that is stopped on purpose is in the inventory.
     - **Prices for a month:** a disk 1 for 10 GB, a snapshot 1 for 20 GB, an Elastic IP 5, a running server by its type (10, 20, 40, 80), a stopped one 0. Buckets don't count. Each ID counts for itself, so the disk of a server isn't in the server's price.
     - **The most expensive unused thing** is one of three, at random: the running server, the single disk far away, the stopped server's disk. A used disk costs more than all of them. IDs, sizes, owners and the sum are new at every setup.
     - **The answers** are in `~/bill/answer.txt`: `most expensive: <ID>` and `sum: <number>`. Letters, spaces, `=`, `$` and `.00` don't matter; a name instead of an ID isn't enough. When the sum is the one of a typical mistake (one region only, the stopped server counted as running, attached things left out, everything counted), the reason says which; setup draws again until no two of these sums are the same.
     - **What counts is the start:** who stops the running server before adding up gets a smaller sum that is right by the price list. The README and the answer file say "before you stop or delete anything", and there is a reason of its own for it, only when that server is stopped or gone and the number fits exactly.
     - **The check gives no part of the answer away:** how many unused things are left it says for a region only after something was deleted there.
     - **Just after a start of Floci** (less than two minutes) the check waits up to 20 s for the servers in use that are still written down as stopped. Not with `devlab_cloud_machines_ok`: that looks only into `us-east-1`, and would wait at each check after a learner has stopped `shop`.
     - **At most 16 buckets** are looked at, so that the worst case stays under 600 s (about 500 by the code).
     - **What is deleted by mistake** can't be brought back with the same ID: the reason says Reset. What is only detached or stopped can be mended, and the reason has the command.
     - **Owners:** the tag's value is compared with the inventory, not only its key; a disk has the owner of its server. Addresses and snapshots need no tag. Servers, disks and buckets that the learner has made in the two regions need the tag with any value; own addresses and snapshots, and other regions, aren't looked at.
     - **The check only reads** (9 lists, the `readme.txt` of the two buckets, then the tags of the buckets), so nothing of it can stay behind. It has no control of D86: no line rests on a refusal.
     - **From Floci's source:** `describe-snapshots` ignores filters by tag and shows everything; `release-address` takes an address that is in use without an error (as AWS does in a default VPC); an attached Elastic IP shows the server's own address, its ID stays; `ami-devlab` is in every region; all dates are of the setup. The README has what a learner can notice.
9. **Lab 6.7.** (security-reviewer: floci-gcp's services and ports, D91.)
   Results (2026-12-29, again on 2026-12-31, amd64): the check takes 3 to 6 s; all 58 cases as expected (wrong solutions with their own reasons, right ones that pass); no packet went to a wrong endpoint. Decided, for review:
     - **The names:** the project is `acme-` and 6 random characters, new at each setup. In it the learner builds the bucket `PROJECT-prices` with `prices.csv`, the account `price-reader` and the service `shop` (which runs as `price-reader`). The word that the app says and the
       prices are random, too. Setup makes `PROJECT-salaries`, the "other bucket". `provider.tf` is given, so the learner doesn't fight with endpoints.
     - **OpenTofu logs in with a key file** of `deployer` (`~/.google/deployer.json`) that asks for its tokens in the VM. The README and the tutorial say that a key file is the last choice in the real cloud.
     - **Nine lines.** More than the plan's sentence: all parts are in the state (an empty plan says nothing about things made by hand), and the service runs as `price-reader` ("as written"). `price-reader` may have *no* role in the project, not only no `editor` or `owner`.
     - **Tried and read.** Refusals are tried, and count only when `price-reader` can read. The bucket's rules are read as well: a role that the emulator doesn't know (`legacyBucketWriter`) or `allUsers` with such a role has no effect here, but on the real Google Cloud.
     - **The control** is an account and a bucket of the check's own: it must get 200 for reading and 403 for writing, a stranger and a made-up token must be refused. Otherwise the four lines about the bucket say "the test itself didn't work".
     - **The learner's code** runs as in 6.5 (`devlab_cloud_code`), and here its scope may also only talk to the loopback and the emulator's network (`IPAddressDeny=any`). That stops direct connections of tofu and its providers: a module from the internet, a wrong endpoint. It is no wall against code that wants
       out: `learner` may use docker and sudo, and DNS questions go on to the network. It works, and 6.5 and 6.8 have it, too.
     - **Cloud Run after a restart** [source]: Docker doesn't start its containers again, and a visit that comes before they run makes the emulator forget them (503 for ever, with an empty plan). So `devlab_gcp_start` installs a small service, `devlab-gcp-back`, that starts them with Docker, and the check waits up to
       30 s for it; if they don't come, it visits nobody and says so. A 503 that happens all the same: the check and the README name `tofu apply -replace=…`.
     - **Nobody else:** the tutorial leads to an account (`tea-guest`) with a storage role in the project, and with a state of its own, so the plan of the task stays empty. So every other member with a role on the bucket, or with `storage.*`, `editor` or `owner` in the project, fails with its name.
     - **The newest version has to run** [source]: after a typing error in the image the old version goes on answering, and the plan can be empty. The check compares `latestCreatedRevision` with `latestReadyRevision`.
     - **The image is called `localhost/devlab/hello:1`** (a second tag, made by setup). `devlab/hello:1` alone is a name on Docker Hub that anybody could own; a wrong tag would bring his image. With another name that is still possible, and the README warns.
     - **Longest possible check:** 125 s until the cloud answers, 15 s for the lock and the cleaning, 115 s for OpenTofu, 195 s for 39 requests that each take almost 5 s, 57 s for Cloud Run: about 510 s of 600. With each failing line asking once more whether the emulator is there (45 s), the leftovers of a killed check (25 s) and the list of the file (5 s) about 585 s. When the emulator hangs, about 345 s, because three requests without an answer end the waiting.
     - **Roles of one's own** on the bucket aren't looked into: they fail with a reason of their own, and the README says to take one of Google's.
     - **The file's access list (ACL)** has no effect here and opens the file on the real Google Cloud, so the check reads it, as it does with `allUsers` in a role that the emulator doesn't know. A ready-made list (`predefined_acl`, `default_acl`) is read from the state.
     - **Accepted gaps:** `ignore_changes` in the learner's code hides differences; a role of one's own in the project isn't looked into, when another account has it.
     - **Lint:** the lab requires 6.5, so it has to be merged after it.
10. **Lab 6.8.** (security-reviewer: a key in a chat file, a role that the check tries.)
   Run in a VM (2026-12-29) with the changes of the first code review and security review (marked [review] below; the check has 9 lines since then): setup 121 s, the solution 29 s, the check 9 of 9 three times in 63 to 70 s, the tutorial 192 s. The long series ran on 2026-12-30, also over what the second reviews changed (marked [review 2]): 98 wrong and right solutions, kills, missing and hanging answers, a frozen emulator, no internet, the emulator, Docker and the VM stopped, and the run with `devlab`. It found that entries in a target group made by hand could make a new server look well (see 6.5); three more wrong solutions show that this is closed. Decided, for review:
     - **`devlab_cloud_with_network <text>`** is in `cloud.sh` now, added without changing a function that was there: 6.5's end state with a role, the bucket `acme-settings`, the key pair `acme` and the user `builder` (EC2, load balancers, Auto Scaling, S3, IAM). The code is applied by `learner`, so the state is his. It returns when two servers show the text.
     - **The story leaves traces:** the chat `~/evening.txt` says that the settings have moved to `shop-window/2027/` (agreed, they stay there) and has the key of `helper`; the plan shows the rule for SSH; the servers' logs show the rest. The README names the symptoms and says that some of it can't be seen on the page, but not how many faults there are. Hint 3 does.
     - **Setup proves the story:** the page works first; after the change it is down, both new servers stopped at the typing error, the plan wants to change only the group `web`, and helper's key works. Only then it writes its last note, and without that the check says "Reset".
     - **The page and the new server:** twelve right answers in a row, only from servers of the Auto Scaling group in the state; then one is taken away, and a new one has to answer with the text within 90 s. How many requests fail meanwhile isn't judged here (6.5 does).
     - **SSH, "as written":** every rule of every group in the state and of the running servers that opens port 22, in any form (range, all ports, IPv6, prefix list, another group), may have only the office's address as its source, which is this VM's own. No rule for SSH at all passes, too.
     - **The load balancer's way in, "as written" [review]:** for the port of each target group that the Auto Scaling group uses, the groups of each server together must let a group of the load balancer in, and besides it at most the office. This finds an app and a target group on port 8000 with a rule for 8080 (on AWS: 504), and the port open for everybody. An address range instead of the load balancer's group fails, too; the README says so. Such a range does let the load balancer in, so the reason calls the port "open", and never says 504 [review 2]. The line is only judged when the page works: before that it would tell the learner the port.
     - **Policies made by hand [review]:** a plan says nothing about a second inline policy, an attached policy or a policy of the bucket. So the check compares: the servers' instance profile and role are in the state, each inline and attached policy too (for one of the account's own also its text, `aws_iam_policy`), and a policy of the bucket. The state alone isn't enough:
       after a refresh OpenTofu writes what it has found into `inline_policy` and `managed_policy_arns` of the role and `policy` of the bucket, also when it was made by hand. These count only when the code has them (`configuration` in the JSON of the plan). `aws_iam_role_policies_exclusive` doesn't count: it has names and no text. A `dynamic "inline_policy"` block probably isn't in that JSON and would be called "made by hand"; accepted, the block is deprecated.
       The reason says to delete the thing by hand first, and then to write it into the code: `tofu apply` can't make a policy, a role or a profile that exists. Or `tofu import`. "Reset" is only for an apply that was killed [review 2].
     - **The old copy [review]:** when `shop-window/settings.env` is back, the page's line fails: from outside nobody can see which file the page has read. Copies at other places aren't looked for.
     - **The text in the user data [review 2]:** the page's line fails, too, when the user data of a launch template in the state has the text in it, also packed with gzip. A comment line doesn't count. The reason never prints the text.
     - **The role is tried** with its own keys from a server's metadata address: it must read the settings, and twelve other things must be refused (two foreign files, writing over the settings with the same text, two new files, one for the tea room, deleting, listing with and without a prefix, the bucket's policy, IAM, EC2). `shop-window/*` passes: that is all the shop window's.
     - **The role's policies are read, too [review 2]:** twelve tries can't show everything a role may do. When all its policies are in the code, their texts are in the state, and each "Allow" may only name `s3:Get…` (or the action `s3:HeadObject`, which doesn't exist but is often written) on `acme-settings/shop-window…`.
       `s3:GetObject` on the bucket itself passes, because it gives nothing. A policy of AWS's own (`arn:aws:iam::aws:…`), `NotAction` and `NotResource` fail. Listing fails, also with a prefix: the README says so. This also finds `s3:DeleteObject` on the settings file itself, which can't be tried.
     - **Limits [review]:** the scope of the learner's code stops direct connections of tofu and its providers out of this VM, as in 6.5 and 6.7. It is no wall against code that wants out. The load balancer's name must be one of `….localhost.floci.io`, because `curl --resolve` doesn't hold a number; answers of AWS have a limit of 10 MB; what setup writes late into the home doesn't follow links, and a `~/.ssh` that is a link becomes a folder again, with its `authorized_keys`.
     - **The key:** refused, and `helper` has no active key, also no new one. Deleted, inactive, or the user deleted: all pass.
     - **Order and time:** what has nothing to do with the code (key, bucket, D86's control) is asked while OpenTofu plans. OpenTofu has ended by second 300 at the latest. After that no part begins when its longest time doesn't fit before second 490; then it is "not tested yet", and the lab doesn't pass. The longest time is the part's own waiting and the questions that can hang (65 s each) before it stops: mostly one, and two for the servers (Auto Scaling, then one of the three about the servers and groups) and for the role (the file with the role's keys, then as the root) [review 2].
       After second 490 come only the last lines, the look at the note and the cleaning (5 s, and 65 s when `aws` hangs). Each line that fails asks first whether the emulator is well, and that can take 5 s. By the code the longest possible check is about 590 s of 600. Only when `aws` answers and then hangs at the deleting can it take longer; then it is ended, and the next check cleans up first.
     - **Accepted gaps:** `ignore_changes` hides differences (there is no plan without a state here, as 6.5 has); rules by hand for other ports than 22 and the target group's, when the group's rules are resources of their own; the text hidden in the user data in another way than gzip (in two halves, for example); what a policy of the bucket gives the role beyond the twelve tries; more than 20 servers (the reason says so); whether the postmortem says something true.
     - **Copied from 6.5 and 6.7:** the block "copy, init, backend, plan, state", about 25 lines, is there a third time now, and `visit` too. Moving it into `cloud.sh` would mean testing 6.5 and 6.7 again, so it is proposed for later, not done.
11. **Prepare v0.9.0** (release-engineer; security-reviewer: everything since v0.8.0): newest Floci with (a), (e), (g), (k) repeated; notes; README; 6.2 and 6.5 by
    hand with the packaged app on Windows. **No tag without the owner's yes.**

    *Done (2026-12-31 and 2027-01-01):*
    - **Emulators:** Floci 2.8.0 and floci-gcp 0.17.0 (#130). (a), (e) and (k) are covered by the series on the new versions: 6.1 49 cases, 6.2 80,
      6.3 110, 6.4 73, 6.5 87, 6.6 90, 6.7 61, 6.8 104; what came out otherwise than written down is the same as before the bump, and is in #130. (g): all
      eight labs without internet, solved and checked twice, no image pulled.
    - **What leaves the VM:** `tcpdump` while all eight labs were set up, solved and checked, twice. From the labs: no connection to the internet, only
      a question for the name `metadata.google.internal` and the address 169.254.169.254 ("am I on Google's cloud?"), without an answer. Besides them:
      in the first run a few packets with 1.1.1.1, from the test's own look at the connection (without it, in the second run, they were gone); in the
      second run Ubuntu's own jobs (`changelogs.ubuntu.com`, `cdn.fwupd.org`, the time), after the computer had slept and the VM's clock had jumped.
    - **floci-gcp 0.18.0** came out on 2026-12-31, after the tests had begun. Its notes name no security fix, and most of it is about services that are off
      here; so 0.17.0 stays for this release. On 2027-01-01 both tags still had the pinned digests, and there were no new advisories.
    - **Security review of everything since 0.8.0** (by reading): nothing critical, high or medium. Its points about the texts are fixed.
    - **The packaged app on Windows 11** (the zip, built as `release.yml` does, with an empty home folder, so with a new VM): `doctor` is green, `list` shows
      73 labs. *6.2:* first start 462 s with making the VM; fails before, all 7 lines pass after, twice (25 s); after a reset (65 s) it fails again. *6.5:*
      start 66 s; fails before; solution 93 s; all 7 lines pass, twice (41 and 40 s); after a reset it fails again. The start page, the pages of 6.2, 6.5 and
      6.8, VMs and Settings open. Without login 401, with another Host 421; it listens on 127.0.0.1 only.

    **Yes for this release:** not yet given.
Every lab step: solved twice, every tutorial command run as `learner`, all "must fail" and "must pass" cases tried, the check killed at three moments, setup on a
solved VM, once with the internet cut, once after a restart of the VM (if a machine isn't back, the check says "Reset", instead of blaming the learner); `tester` and `code-reviewer` before the merge.

If time gets short, 6.6 and 6.7 can be left for later without touching the others.

## CI time (estimates; step 3 on measures them)
| Part | Minutes |
|---|---|
| Runner, Multipass, disk clean-up, creating `cloud` | 9–13 |
| 6.1, 6.6, 6.7: 2–3 each | 6–9 |
| 6.2, 6.3: 3–4 each | 6–8 |
| 6.4, 6.5, 6.8: 5–7 each | 15–21 |
| **sum** | **36–51** |

Under D42's 60 minutes. Disk: one VM of about 8.5 GB of the runner's 39 GB. `labs-e2e-modules.py` and `course.yaml` are shared, so steps 2a and 3 run all modules once each.

## Tests (for `tester`)
- Per lab: "Check verifies", "Must fail", "Must pass" above are the list. Each wrong solution fails its own lines and no other; an INFO names the reason.
- **The controls:** switch each of the four settings of D86 off by hand in a solved VM: every line that depends on it must fail with "the test itself didn't work", never pass.
- Floci stopped, Docker stopped, `AWS_ENDPOINT_URL` unset or pointing elsewhere: a FAIL with its reason, no hang, and no request leaves the VM.
- A real-looking key (`AKIA…`) in the learner's profile, the seed of the second factor and the database's password are never printed.
- 6.1: Check directly after the learner took on `deployer`, and twice in a row: both pass, and the learner's code of the next 30-second step works.
- Kill the check (`kill -KILL`) while its own user, machine, database or a missing group member exists: the next check passes, and nothing with `devlab-check` is left.
- A machine without a role, whose environment has the `test` keys: every line about its rights fails.
- **The key `test` in the learner's profile** `reader` or `deployer`: every line that uses it fails with "the test itself didn't work", none passes.
- A profile with `credential_process`, a plugin in `~/.aws/config`, a value with spaces or `$(…)`: nothing runs as root, and the message is clear. `AWS_ENDPOINT_URL` of another host in the learner's files: no request goes there.
- During a check: `ps` and the journal show no key, seed or password.
- `ss -ltn` with everything of a lab up; a port opened on all interfaces by hand: `cloud.sh` stops.
- 6.4: Check before `~/friday.sh`; `vouchers.sql` before the shop's first start; `friday.sh` without a snapshot, with one that is older than `vouchers`, before the shop's tables exist, and twice; a wrong password; Check with the protection off: the database is still there afterwards.
- Learner's work outside the task (own buckets, own machines, the tutorial's tea shop) survives a check and doesn't fail it; 6.6 is the exception, and its README says so.
- `tofu.sh`: with the default list, `cap`'s files are the same as before; wrong SHA-256 refused; an extra, changed or missing file is noticed and repaired; `init` offline for all three providers.
- `labs-e2e-modules.py self-test`; a change of `vm-lib/cloud.sh` selects module 6 only.
- Time and memory of each check against the tables above; the numbers go into this plan.
- No outside account: `grep` the module for hosts other than the lab's; `tcpdump` during one lab with the internet on.

## Risks
1. **The emulator is wrong somewhere**, and a learner believes it. Hence D86's three words, "What is different" in each README, and checks only on behaviour that the spike has seen.
2. **Floci changes fast** and may stop, as LocalStack did. The version is pinned and MIT; an old one goes on working offline. A bump repeats four of the spike's questions.
3. **"Unknown action = allowed"**: a learner's policy can look too narrow for AWS and still work here. The checks test what the task names; the README says that AWS is stricter.
4. **Machines are containers:** no systemd, no kernel, no `reboot` lesson. Module 2 taught those on real VMs.
5. **The `aws` provider is big** (174 MB packed, 815 MB unpacked), but 3 GB of memory are enough (h).
6. **Docker Hub** was slow before (D28, D67). `mirror.gcr.io` has both digests today [review]; a digest that nobody pulls may drop out there. Then only Docker Hub is left, and Floci's program on GitHub.
7. **AWS CLI's signing key ends on 2027-07-01**; only a bump after that needs the new one.
8. **arm64** isn't tried on real hardware (D25). All pins have arm64 builds.
9. **Two emulators, one maker:** if the project stops, both go. For one Google lab that is accepted.

## For the owner's review
Nothing here blocks the work; each can be changed later at the cost named.
1. **Floci, not AWS's own emulator** (D81). Floci can refuse and run things; AWS's has the better name but says it isn't for rights. Change: the check code of all labs.
2. **Google Cloud is one lab, without machines** (D82). More isn't truthful today. If you'd rather have none, 6.7 goes and the module is called "AWS".
3. **No AI service, no working budget alert, no scaling by load** (D87). They would only be typed in and read back.
4. **The module stands between 5 and 7** and teaches OpenTofu in two cards (D88), although 9.1 has the real lesson. The other way is to put it last.
5. **A new VM of 3 GB with ~0.95 GB of downloads** (D83), instead of a heavier `docker` VM.
6. **A young project with many security holes so far** (D81, D91): 38 advisories, 9 critical, one a way around the enforcement of rights that our checks rely on. Those of December are fixed in 2.7.0, the lowest version
   we allow. Accepted because it runs only inside a throwaway VM, on 127.0.0.1, with made-up data; more will come, so each release of devlab needs a bump.
7. **The price list in 6.6 is made up.** Real prices change and differ by region; a wrong "real" price would be worse.
8. **If the spike says no** to rights or the packet filter in both Floci and MiniStack, the module gets smaller instead of faked. You would hear before that.

## Sources (read 2026-12-27)
Floci: [README](https://github.com/floci-io/floci) · [releases](https://github.com/floci-io/floci/releases) · [image](https://hub.docker.com/r/floci/floci) ·
[EC2](https://floci.io/floci/services/ec2/) · [IAM](https://floci.io/floci/services/iam/) · [ELB](https://floci.io/floci/services/elb/) ·
[Auto Scaling](https://floci.io/floci/services/autoscaling/) · [RDS](https://floci.io/floci/services/rds/) · [S3](https://floci.io/floci/services/s3/) ·
[budgets](https://floci.io/floci/services/budgets/) · [settings](https://floci.io/floci/configuration/environment-variables/) ·
[storage](https://floci.io/floci/configuration/storage/) · [Docker](https://floci.io/floci/configuration/docker/) ·
[advisories](https://github.com/floci-io/floci/security/advisories) ·
["no telemetry" (author's post)](https://dev.to/hectorvent/meet-floci-a-fast-free-no-strings-aws-emulator-no-auth-token-no-quotas-2gdh)

floci-gcp: [README](https://github.com/floci-io/floci-gcp) · [Compute](https://floci.io/floci-gcp/services/compute/) ·
[IAM](https://floci.io/floci-gcp/services/iam/) · [Cloud Run](https://floci.io/floci-gcp/services/cloud-run/) ·
[Cloud Storage](https://floci.io/floci-gcp/services/gcs/) · [image](https://hub.docker.com/r/floci/floci-gcp)

Others: [AWS Emulator, guide](https://docs.aws.amazon.com/emulator/latest/userguide/what-is-service.html), its
[security page](https://docs.aws.amazon.com/emulator/latest/userguide/security.html), [fidelity](https://docs.aws.amazon.com/emulator/latest/userguide/fidelity.html) and
[code](https://github.com/aws/aws-emulator) · [MiniStack](https://github.com/ministackorg/ministack) · [LocalEmu](https://github.com/localemu/localemu) ·
[Moto, IAM](https://docs.getmoto.org/en/latest/docs/iam.html), [server mode](https://docs.getmoto.org/en/latest/docs/server_mode.html),
[releases](https://github.com/getmoto/moto/releases) · [LocalStack's change (secondary)](https://www.buildmvpfast.com/blog/localstack-archived-github-account-required-open-source-2026) ·
[Google's emulators (secondary)](https://antifailure.dev/docs/guides/gcp)

Tools: [`aws` provider builds](https://github.com/opentofu/terraform-provider-aws/releases) · [`google` provider builds](https://github.com/opentofu/terraform-provider-google/releases) ·
[`AWS_ENDPOINT_URL` in the provider](https://github.com/hashicorp/terraform-provider-aws/blob/main/website/docs/guides/custom-service-endpoints.html.markdown) ·
[AWS CLI, versions and signature](https://docs.aws.amazon.com/cli/latest/userguide/getting-started-version.html) · [its changelog](https://github.com/aws/aws-cli/blob/v2/CHANGELOG.rst)
