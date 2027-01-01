# devlab

**devlab** is a free, open-source DevOps practice lab that runs entirely on your own computer.
Every lab starts with a short lesson: read a step, click **Run it**, and the command runs in a real
Ubuntu VM in your browser. Then you practice: solve the task, click **Check**, and see exactly what
passed. Break things freely: every lab resets in one click.

![A lesson: the steps on the right, their commands run in the terminal on the left](docs/images/lesson.png)

**v0.9 covers eight modules and a Capstone, 73 labs.**

**Module 1, Foundation** (one or two VMs):

1. shell basics
2. a full disk
3. users and permissions
4. runaway processes
5. a bash backup script
6. a systemd service
7. fixing a broken service from its logs
8. ports and the firewall
9. two machines talking (tcpdump)

**Module 2, Rented VMs**: the everyday work on a few servers (`lb`, `web1`, `web2`, `db`, up to
three at a time):

1. a static site with nginx
2. nginx as a reverse proxy for the shop
3. a DNS server for the lab network (dnsmasq)
4. two apps behind one nginx
5. nightly backups with restic
6. an LVM snapshot before a risky change
7. a PostgreSQL server for the shop
8. the orders table is gone (boss: restore one table from the last good dump)
9. a deploy script that rolls back by itself
10. a load balancer that fails over fast
11. locking down SSH and the firewall
12. the site is down at 3 am (boss: three faults on three machines)

**Module 3, Docker** (one VM with Docker Engine and the base images ready):

1. running containers: ports, limits, volumes, logs
2. a Dockerfile for the shop
3. containerizing a Django app (secrets, data on a volume, gunicorn)
4. the whole stack with Docker Compose
5. a smaller image with a multi-stage build
6. fast builds with the layer cache
7. your own image registry
8. the stack on a fresh server (boss: install Docker the safe way, four faults)

**Module 4, Kubernetes** (one VM with a small cluster of three nodes ready to use):

1. looking around a cluster: nodes, namespaces, logs, labels
2. an app that heals itself, behind one address (Deployment, Service)
3. rolling out a new version, and back
4. health probes for a slow starter
5. settings, passwords and a database (ConfigMap, Secret, StatefulSet)
6. scaling with the load
7. a front door: Ingress, and a canary release with the Gateway API
8. sharing the cluster between teams, and emptying a node for maintenance
9. four broken apps (boss)

**Module 5, CI/CD** (one VM with its own Git server, pipelines, image registry and a small cluster; no
account anywhere needed):

1. a first pipeline, and a main branch that only takes green changes
2. build and push an image for every commit
3. your own runner, as a safe service
4. staging by itself, production by hand
5. the same pipeline in Jenkins
6. the same pipeline in GitLab CI (optional: a VM of its own with 6 GB of memory)
7. the pipeline nobody trusts (boss: four faults between `git push` and production)

**Module 6, AWS and Google Cloud** (the cloud, simulated in one VM on your computer: no account, no card, no
bill. You use the real tools, the `aws` command and in three labs OpenTofu, and every lab says what is different
in the real cloud):

1. who may do what: users, groups, roles and a second factor (IAM)
2. the first server, from a launch template, with a firewall around it (EC2)
3. files without keys: a private bucket and a role for the server (S3)
4. a managed database, and getting it back from a snapshot (RDS)
5. the network in code: two zones, a load balancer, servers that replace themselves
6. the bill: find what nobody uses, add it up, delete it
7. the same on Google Cloud: a bucket, a service account, Cloud Run
8. the shop window is down (boss: five faults, repaired in the code)

**Module 7, Observability** (one VM with a small shop, customers who visit it all the time, and
Prometheus, Loki, Grafana and Alertmanager; 7.1 uses the Kubernetes VM of Module 4):

1. where logs go, and logs that don't fill the disk
2. JSON logs, and one request followed by its id
3. logs to Loki, and questions in LogQL
4. metrics with Prometheus, and questions in PromQL
5. a Grafana dashboard from files
6. alerts that wake somebody only when it matters
7. the API is slow (boss: three causes, and a report with the proof of each)

**Module 8, Security** (the VMs of Modules 2 and 5, and one with OWASP Juice Shop; you attack only your
own lab machines):

1. the database behind a private WireGuard network
2. which doors are open: `nmap`, the firewall, fail2ban
3. breaking into a shop that is full of holes on purpose
4. finding such holes in a real shop, and repairing its code
5. a pipeline that stops images with known holes
6. leaked passwords in the Git history, and a gate for the next one
7. secrets in Git, encrypted with SOPS and age
8. the security audit (boss: six weaknesses on three machines, and a report)

**Module 9, Capstone** (one VM with everything at once: a Git server with pipelines, a small cluster, OpenTofu;
five labs that build one online shop, step by step):

1. the platform as code (OpenTofu, with its state encrypted in Git)
2. from a push to customers in three minutes, and back by itself when a version is bad
3. HTTPS, and walls between everything that needn't talk
4. alerts that wake you when the shop is broken, and only then
5. the cluster is gone (boss: rebuild all of it from Git and last night's backup)

See [project.md](project.md) for the whole plan.

## What you need

| | Minimum | Recommended |
|---|---|---|
| Memory | 8 GB RAM | 16 GB RAM |
| CPU | 2 cores, virtualization on (VT-x / AMD-V) | 4+ cores |
| Disk | 30 GB free | 50 GB free |
| OS | Windows 10/11 (Home or Pro), macOS 13+ (Apple Silicon or Intel), Ubuntu 22.04+ | |

You also need an internet connection: VMs download Ubuntu images and packages.

The last Module 2 labs run three VMs at once: about 3 GB of memory with the **lite** profile
(1 GB per VM), 6 GB with **standard** (2 GB per VM). On an 8 GB computer, choose lite in Settings
before you start Module 2. All of Module 1 and 2 together need about 20 GB of disk for their VMs.

Module 3 runs one VM with 2 GB of memory and 2 CPUs on both profiles (its labs build images and run
a four-container stack). Creating it the first time downloads about 0.7 GB (Docker and the base
images) and takes about 8 to 10 minutes; later starts and resets take under a minute. It needs
about 8 GB of disk. If you finished Modules 1 and 2,
free their disk first: Settings → **Delete all devlab VMs** (your progress stays).

Module 4 runs one VM with 4 GB of memory and 4 CPUs on both profiles (three Kubernetes nodes and the
apps on them). 16 GB of memory is recommended; on an 8 GB computer close other programs, above all
the browser's other tabs. Creating the VM the first time downloads about 0.9 GB (Docker, Kubernetes
and the images) and takes about 5 to 15 minutes, depending on your connection; later, starting a lab
takes one to two minutes. It needs about 8 GB of disk.

Module 5 also runs one VM with 4 GB of memory and 4 CPUs. Creating it the first time downloads about
1.3 GB (the Git server Gitea, its runner, Go, Docker, Kubernetes, Jenkins, and Module 8's scanners) and
takes about 10 to 25 minutes; later, starting a lab takes one to two minutes. Lab 5.6 is the only one with another
VM: GitLab needs 6 GB of memory, downloads another 1 GB and takes about 10 to 20 minutes the first
time. Skip it if that is too much; no other lab needs it. Each VM needs about 7 GB of disk.

Module 6 runs one VM with 3 GB of memory and 2 CPUs. Creating it the first time downloads
about 1 GB (the emulators and their images, Docker, the AWS command line, OpenTofu with its AWS and Google
providers) and takes about 5 to 20 minutes. It needs 6 to 9 GB of disk. It was not tried yet on a computer
with an ARM processor, such as a Mac with Apple Silicon.

Module 7 runs one VM with 4 GB of memory and 4 CPUs (lab 7.1 uses the VM of Module 4). Creating it
the first time downloads about 0.9 GB (Prometheus, Alertmanager, node_exporter, Loki, Grafana Alloy,
Grafana, Java, PostgreSQL, nginx) and takes about 10 to 20 minutes; later, starting a lab takes one to
two minutes. With everything running it uses about 1.5 GB of its memory and about 7 GB of disk. On an
8 GB computer, close other programs, above all the browser's other tabs.

Module 8 uses up to three VMs of Module 2 (8.1, 8.2, 8.8), the VM of Module 5 (8.5 to 8.7), and for 8.3 and 8.4
one more with 2 GB of memory and 2 CPUs. Creating that one the first time downloads about 0.6 GB (Docker,
Juice Shop, Java, PostgreSQL and the shop's libraries) and takes about 5 to 20 minutes; it needs about
4 GB of disk. A Module 5 VM made by devlab 0.5 or 0.6 downloads another 0.3 GB at every start of 8.5 to
8.7, until you delete it once and let devlab make a new one (1.3 GB).

Module 9 runs one VM with 4 GB of memory and 4 CPUs. Creating it the first time downloads about 2 GB (what
Modules 4, 5 and 7 use, OpenTofu, and the shop's libraries) and takes about 10 to 20 minutes, longer on a slow
connection. Later, starting a lab takes from one to five minutes, because devlab builds what the labs before it had built. It needs about
9 GB of disk, and up to 25 GB if you work in it for long. 16 GB of memory is recommended. The labs
use what Modules 4, 5, 7 and 8 teach.

devlab runs its VMs with [Multipass](https://canonical.com/multipass) from Canonical. Install it
first:

- **Windows:** the installer from [canonical.com/multipass/install](https://canonical.com/multipass/install)
  (version 1.17 or newer; works on Windows Home). Virtualization must be on in the BIOS/UEFI.
- **macOS:** the installer from the same page, or `brew install --cask multipass`.
- **Ubuntu/Linux:** `sudo snap install multipass`.

## Install devlab

Download the file for your system from the
[latest release](https://github.com/Abdurokhman-Kahramonov/devlab/releases/latest):

| System | File |
|---|---|
| Windows | `devlab-<version>-windows-x64.msi` (or the `.zip`: unzip anywhere and run `devlab-ui.exe`) |
| macOS, Apple Silicon (M1–M4) | `devlab-<version>-macos-arm64.dmg` |
| macOS, Intel | `devlab-<version>-macos-x64.dmg` |
| Ubuntu/Debian | `devlab-<version>-linux-x64.deb` (or the `.tar.gz`) |

`SHA256SUMS` in the release lists the checksum of every file.

### Windows
1. Run the `.msi`. devlab is not code-signed yet, so Windows SmartScreen may say "Windows protected
   your PC": click **More info → Run anyway**.
2. Start **devlab-ui** from the Start menu or the desktop. Your browser opens devlab.
3. Optional, to use the `devlab` command in a terminal, run this once in PowerShell and open a new
   terminal:
   ```powershell
   [Environment]::SetEnvironmentVariable("Path", [Environment]::GetEnvironmentVariable("Path", "User") + ";$env:LOCALAPPDATA\devlab", "User")
   ```

### macOS
1. Open the `.dmg` and drag **devlab** to Applications.
2. devlab is not signed yet, so macOS blocks it the first time. Open it once; then go to **System
   Settings → Privacy & Security** and click **Open Anyway** next to the devlab message. (On macOS
   13–14 you can also right-click the app → **Open**.)
3. Optional, for the `devlab` command, run this once and open a new terminal:
   ```bash
   echo 'export PATH="/Applications/devlab.app/Contents/MacOS:$PATH"' >> ~/.zshrc
   ```

### Ubuntu/Debian
```bash
sudo apt install ./devlab-<version>-linux-x64.deb
sudo ln -s /opt/devlab/bin/devlab /usr/local/bin/devlab   # optional: the devlab command
devlab                                                      # opens devlab in your browser
```

## Your first lab (about 15 minutes)

1. Open devlab. It checks your computer first (Multipass, memory, disk); if something is missing,
   the **Setup** page tells you how to fix it.
2. The course map shows your next lab at the top. Click **Start with the lesson** to open
   **1.1 Find your way around the shell** (later the button says **Continue the lesson**).
3. Click **Start machine** at the top. The first start downloads the Ubuntu image and creates the
   VM `lab1`: this takes a few minutes once, later starts are much faster.
4. **Learn:** go through the short steps. **Run it** types a step's command into the terminal for
   you, and a quick question now and then checks that it made sense.
5. **Practice:** the task, and what "done" means. Do it in the terminal. Stuck? The hints open one
   at a time.
6. Click **Check**. Each requirement gets a ✓ or a ✗, and a note says what is still missing. Fix
   it and check again.
7. Messed something up? **Reset** gives you a clean VM with the lab set up again.

Your progress is saved. The course map always offers the lab you were on, and where you stopped.

![The course map: the lab you are on at the top, then every module and how much of it is done](docs/images/course-map.png)

![Practice: the task on the right, and after Check what passed and what is still wrong](docs/images/check.png)

## The `devlab` command

Everything in the UI also works from a terminal. If devlab isn't running, the command starts it.

```
devlab                 # open devlab in the browser (same as: devlab ui)
devlab list            # the course and your progress
devlab start 1.1       # start a lab (shows the progress)
devlab check 1.1       # check your work: exit code 0 = solved, 1 = not yet
devlab hint 1.1 2      # hint number 2
devlab reset 1.1
devlab vms             # the lab VMs and their addresses
devlab stop-all        # stop all VMs (frees memory; your work stays)
devlab doctor          # check this computer
devlab quit            # stop devlab (VMs keep running)
```

## Troubleshooting

- **Something is red on the Setup page:** each line says how to fix it. `devlab doctor` shows the
  same in a terminal.
- **Start fails:** the log panel says what went wrong. Full logs are in `~/.devlab/logs/`
  (Windows: `%USERPROFILE%\.devlab\logs`).
- **The computer is slow:** devlab runs only the VMs of the current lab. `devlab stop-all` stops
  them. Settings → **lite** profile makes new VMs smaller (1 CPU, 1 GB).
- **A lab is in a strange state:** click **Reset**.
- **After a computer restart a lab with several VMs fails:** the VMs get new addresses, and
  devlab updates `/etc/hosts` in them, but settings that hold an address (a DNS forwarder, a
  firewall rule, nginx's upstream) may still have the old one. The lab's task says what to update
  (often `sudo systemctl reload nginx`), or click **Reset**.
- **Finished a module and need disk space back:** Settings → **Delete all devlab VMs**. Your
  progress stays; a lab creates its VMs again when you start it.
- **Module 3: a build fails while downloading** (Maven or pip packages): run it again; the
  download servers fail now and then. Docker's base images are already in the VM, so labs never
  need Docker Hub.
- **Module 4: `kubectl` says "connection refused":** the cluster needs about half a minute after the VM
  has started. Wait a moment and try again; if it stays like that, click **Reset**.
- **Module 5: the web page of the Git server, Jenkins or GitLab doesn't open:** use the VM's address
  (`devlab vms` shows it), not its name, and `http://`, not `https://`. The address can change after
  a restart of your computer. GitLab needs up to a minute after the VM has started.
- **Module 7: Grafana or Prometheus doesn't open:** use the buttons on the lab page, or the VM's
  address with `http://` (`devlab vms` shows it). The login is `learner` / `learner-devlab`.
- **A VM's first start fails:** devlab shows the lines from the VM that say why, often a download
  that failed. Click **Start machine** again; downloads are tried again.
- **Windows: "virtualization is not enabled":** turn on Intel VT-x / AMD-V (SVM) in the BIOS/UEFI.

## Uninstall

1. In devlab, **Settings → Delete all devlab VMs** (or `multipass delete --purge` on each
   `devlab-*` VM).
2. Uninstall devlab like any app (Windows: Settings → Apps; macOS: move it to the Bin; Ubuntu:
   `sudo apt remove devlab`).
3. Delete `~/.devlab` (Windows: `%USERPROFILE%\.devlab`) to remove your progress and the SSH key.

## Safety and privacy

- devlab listens only on `127.0.0.1`. Every page and the terminal require a per-run secret, and
  other websites can't talk to it.
- Lab scripts run only inside the lab VMs, never on your computer.
- No accounts, no telemetry. The only downloads are Ubuntu images, Ubuntu packages, the demo apps
  from this repository's releases, from Module 3 on Docker's packages and official images (pinned
  by digest), for Module 3 the Maven and Python packages the labs build with, for Modules 4
  and 5 Kubernetes (k3s, k3d, kubectl) and k6, for Module 5 Gitea, Go, Node.js, Jenkins with its
  plugins and GitLab, for Module 6 the emulators Floci and floci-gcp, the AWS command line and
  OpenTofu with its AWS and Google providers, for Module 7 Prometheus, Alertmanager, node_exporter, Loki,
  Grafana Alloy and Grafana, for Module 8 OWASP Juice Shop, Trivy with its database, gitleaks and SOPS, and for Module 9
  OpenTofu with its Kubernetes provider, pinned by checksum or digest; the shop's Maven packages come from Maven Central.
- Module 6 also installs Ubuntu and Alpine packages, from their signed archives, not pinned. If you choose another
  database engine in 6.4 or another image in 6.7, the VM downloads it, and devlab hasn't checked it.
- No lab of Module 6 sends a request to a real cloud account; from Amazon's and Google's servers come only pinned
  downloads. That is no wall against commands of your own: never type a real key into the VM.
- The attacks of Module 8 go only to your own lab VMs. Juice Shop can't
  reach the internet; its page makes your browser load two fonts from Google.

## Building from source

Requirements: JDK 25. Lab content contributions: see [project.md §6](project.md) for the lab format.

```bash
./mvnw verify                                    # build + tests + format check
java -jar devlab-app/target/devlab-app-*.jar     # run from source (opens the browser)
./mvnw spotless:apply                            # fix formatting
packaging/package.sh 0.9.0                       # app image + installer (after ./mvnw clean package)
```

## License

Code: [MIT](LICENSE). Lab content (`labs/`): [CC BY 4.0](LICENSE-CONTENT).
