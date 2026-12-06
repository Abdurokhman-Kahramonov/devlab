# devlab

**devlab** is a free, open-source DevOps practice lab that runs entirely on your own computer.
Pick a lesson, and devlab gives you real Ubuntu VMs with a terminal in your browser. Solve the
task, click **Check**, and see exactly what passed. Break things freely: every lab resets in one
click.

![The lesson page: task on the left, a terminal into the lab VM on the right](docs/images/lesson.png)

**v0.1 covers Module 1, Foundation**, in nine labs:

1. shell basics
2. a full disk
3. users and permissions
4. runaway processes
5. a bash backup script
6. a systemd service
7. fixing a broken service from its logs
8. ports and the firewall
9. two machines talking (tcpdump)

Later modules add nginx, PostgreSQL, Docker, Kubernetes, CI/CD, AWS/GCP, observability and
security. See [project.md](project.md) for the plan.

## What you need

| | Minimum | Recommended |
|---|---|---|
| Memory | 8 GB RAM | 16 GB RAM |
| CPU | 2 cores, virtualization on (VT-x / AMD-V) | 4+ cores |
| Disk | 30 GB free | 50 GB free |
| OS | Windows 10/11 (Home or Pro), macOS 13+ (Apple Silicon or Intel), Ubuntu 22.04+ | |

You also need an internet connection: VMs download Ubuntu images and packages.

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
2. On the course map, open **1.1 Find your way around the shell** and read the task.
3. Click **Start**. The first start downloads the Ubuntu image and creates the VM `lab1`: this takes
   a few minutes once, later starts are much faster.
4. Use the terminal on the right to do the task. **Hint** shows hints one at a time.
5. Click **Check**. Each requirement shows **PASS** or **FAIL**. Fix what failed and check again.
6. Messed something up? **Reset** gives you a clean VM with the lab set up again.

Your progress is saved. Starting a lab you already began continues where you left off.

![The course map with Module 1](docs/images/course-map.png)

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
- No accounts, no telemetry. The only downloads are Ubuntu images, Ubuntu packages and the demo app
  from this repository's releases.

## Building from source

Requirements: JDK 25. Lab content contributions: see [project.md §6](project.md) for the lab format.

```bash
./mvnw verify                                    # build + tests + format check
java -jar devlab-app/target/devlab-app-*.jar     # run from source (opens the browser)
./mvnw spotless:apply                            # fix formatting
packaging/package.sh 0.1.0                       # app image + installer (after ./mvnw clean package)
```

## License

Code: [MIT](LICENSE). Lab content (`labs/`): [CC BY 4.0](LICENSE-CONTENT).
