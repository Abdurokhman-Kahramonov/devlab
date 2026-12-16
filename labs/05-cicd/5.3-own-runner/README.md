# Run the jobs on your own machine

The pipeline of `acme/hello` is fine, the tests are fine, and still nothing happens: every run says
**Waiting**. The machine that did the work was switched off last week. A Git server only hands out
jobs; a **runner** does them.

Set up a runner on this VM, properly: as a service, with a user of its own that can do nothing else.

| | |
|---|---|
| Web page | `http://<address of the VM ci>:3000`, user `learner`, password `learner-devlab` |
| Repository | `acme/hello`; one run of it is waiting (tab Actions) |
| Program | `gitea-runner`, installed in `/usr/local/bin` |

## Your task
1. Create a **system user `runner`** with the home folder `/var/lib/runner`. It must not be in the
   groups `sudo` or `docker`.
2. Get a **registration token** for the repository `acme/hello`: Settings → Actions → Runners →
   Create new Runner.
3. As the user `runner`, in `/var/lib/runner`, **register** the runner at `http://ci:3000` with the
   label **`ubuntu-latest`**, so that jobs run directly on this machine (`ubuntu-latest:host`).
4. Write the systemd service **`runner.service`**, which starts `gitea-runner daemon` as this user.
   It starts at boot and comes back by itself when the program dies.

## Done when
- `runner.service` is active and enabled, and runs as `runner`, not as root.
- The user `runner` can't use `sudo` or Docker.
- The server shows the runner online, with the label `ubuntu-latest`.
- The waiting run is finished and green.
- After the check kills the program, the runner is back within 30 seconds and does a new job.

## Commands you'll use
`sudo useradd --system`, `sudo -u runner`, `gitea-runner register`, `sudo nano`,
`systemctl daemon-reload`, `systemctl enable --now`, `systemctl status`, `journalctl -u`.
