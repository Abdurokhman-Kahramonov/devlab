# Plan: M1 — Core engine + Multipass

Status: **done 2026-12-06**. `LabCycleVmTest` (`-Pvm-tests`) passed on Windows 11 / Multipass
1.17.0 / HCS: launch + cloud-init, snapshot `clean`, setup, check FAIL, solve, check PASS, restore,
check FAIL, stop. Real `list`/`info`/`version` output is captured in the test fixtures.

## Goal
Done when: a JUnit/integration run can launch `devlab-lab1`, run setup, run check (FAIL), solve, check
(PASS), reset.

## Design (all in `devlab-core`, plain Java, no Spring)

```
dev.devlab.core
├── DevlabHome            ~/.devlab paths (override: -Ddevlab.home); owner-only file helper
├── ContentDirs           labs/, vms/, vm-lib/ under one content root (override: -Ddevlab.content-dir)
├── Ids                   strict patterns: lab id ^\d+\.\d+-[a-z0-9-]+$, vm name ^[a-z][a-z0-9-]{0,29}$
├── model/                records: LocalizedText, Difficulty, LabDefinition, ScriptRef, LabLink, Lab,
│                         ModuleInfo, Course, VmDefinition, VmSpec, VmState, VmStatus, CheckStatus,
│                         CheckItem, CheckReport, LabStatus, LabProgress, Job, JobType, JobStatus
├── labs/                 Yaml (Jackson 3 YAMLMapper, unknown fields = error, no default typing),
│                         LabRepository, VmCatalog, LabValidator, LintProblem, LabFormatException
├── vm/                   VmProvider, MultipassProvider, MultipassLocator, CommandRunner +
│                         ProcessCommandRunner (the ONLY ProcessBuilder), VmException
├── ssh/                  SshKeyManager, SshClientService, RemoteExec, SshRemoteExec, ExecResult,
│                         ShellSession, ShellSize
├── engine/               LogSink, LabEngine, DefaultLabEngine, JobManager, JobBusyException,
│                         HostsFileSync, CloudInitRenderer, CheckOutputParser, LabNotFoundException
├── progress/             ProgressStore
└── doctor/               DoctorService, DoctorReport, DoctorCheck
```

Key choices:
- **VM name prefix lives in `MultipassProvider` only.** The rest of the code uses `lab1`; the provider
  maps it to `devlab-lab1` and `list()` only returns `devlab-*` instances. Other VMs the user has are
  never touched.
- **Snapshots:** `MultipassProvider.supportsSnapshots()` is true until a snapshot command fails with
  an "unsupported" error, then false (cached). The engine always has the delete+relaunch fallback.
- **SSH as root** for setup/check/hosts sync (key injected by cloud-init with `disable_root: false`),
  **as `learner`** for the terminal. VM address comes from `VmProvider.ipv4()` and is looked up on
  every connect, because IPs change after reboots.
- **Host keys:** `known_hosts/<vm>` per VM. A first-seen key is stored; a changed key is accepted only
  right after a relaunch (`SshClientService.forget(vm)`). Otherwise the connection fails.
- **Jobs:** `JobManager` has a 4-thread pool. Mutating jobs (start/reset/stopAll) hold a single lock,
  and a second one throws `JobBusyException(runningJob)`, which becomes HTTP 409 in M2. Each job
  keeps a 2,000-line ring buffer plus `logs/<jobId>.log`, and listeners can subscribe for SSE.
- **Hosts sync:** a managed block between `# BEGIN devlab` / `# END devlab` in `/etc/hosts`;
  cloud-init `manage_etc_hosts: false` so reboots don't wipe it.
- **Scripts:** uploaded over SFTP to `/opt/devlab/run/<labId>/` and run as
  `bash /opt/devlab/run/<labId>/<script>` with the lab's timeout. Lab ids are validated before they
  appear in any remote path or command.

## Steps (one commit each on branch `m1-core-engine`)
1. Model, `DevlabHome`, `ContentDirs`, `Ids`.
2. `Yaml`, `LabRepository`, `VmCatalog`, `LabValidator` and the `devlab lint` CLI command; add lint to
   `build.yml`.
3. `CommandRunner`, `MultipassLocator`, `MultipassProvider` + JSON fixtures.
4. `SshKeyManager`, `SshClientService`, `SshRemoteExec`, `ShellSession`.
5. `vms/` (profiles, lab1, base cloud-init), `vm-lib/check.sh`, `CloudInitRenderer`.
6. `JobManager`, `ProgressStore`.
7. `CheckOutputParser`, `HostsFileSync`, `DefaultLabEngine`.
8. `DoctorService`.
9. Sandbox lab `labs/00-sandbox/0.1-hello`, `course.yaml`, `LabCycleIT` (`@Tag("vm")`).

## Tests
- Parsers (lab.yaml, course.yaml, vm yaml, check output, multipass JSON) are table-driven, covering
  malformed input, missing and unknown fields, CRLF, empty input.
- Validator: each rule from project.md 6.2 has a failing fixture, and path traversal in `hints`/`script`
  is rejected.
- Engine with `FakeVmProvider` + `FakeRemoteExec`:
  - VM missing → launch + snapshot
  - VM stopped → start, no restore
  - snapshot unsupported → reset uses delete+relaunch
  - launch fails → job FAILED with a clear message
  - setup exits non-zero → job FAILED
  - check timeout → report with a FAIL item
  - second mutating job → `JobBusyException`
  - other devlab VMs stopped on start
- Progress: atomic write, round trip, corrupt file → moved aside + empty progress.
- Real Multipass (`-Pvm-tests`): `LabCycleIT` full cycle on the sandbox lab.

## Risks / open questions
- Multipass JSON fixtures are written from documented output until Multipass is installed on the dev
  machine; they are replaced with captured real output in step 9 (provenance noted in each fixture
  folder).
- Snapshot support on the Windows HCS driver is unknown until step 9.
- Ed25519 in MINA 2.x may need `net.i2p.crypto:eddsa`; added only if the JDK provider isn't enough.
