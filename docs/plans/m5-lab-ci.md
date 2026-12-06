# Plan: M5 — Lab CI

Status: **done** (2026-12-07, #10). All nine Module 1 labs pass on GitHub-hosted ubuntu-24.04 with
KVM in about 15 minutes (two VMs, `lite`). The first run found a real bug: snap-confined Multipass
can't read cloud-init files under the hidden `~/.devlab`, so launch failed for every Linux user;
cloud-init now goes on stdin. Next check: that the nightly stays green for a week.

## Goal
Done when (project.md §14): the nightly run is green and failures point to the exact lab + check
line.

## Decision (open in §17: "Lab e2e CI runner") → D17
GitHub-hosted `ubuntu-24.04` runners with KVM, Multipass from snap (QEMU/KVM driver). Free for a
public repo, nothing to maintain. A runner has 4 vCPUs and 16 GB, enough for the two `lite` VMs
Module 1 uses. The fallback is a self-hosted runner, if hosted runners prove unreliable (more than
one infrastructure failure a week).

## Workflow `labs-e2e.yml`
- Triggers:
  - nightly (02:17 UTC)
  - by hand, optionally for one lab
  - on PRs that change `labs/`, `vms/`, `vm-lib/`, the engine or the workflow. Engine PRs are
    included on purpose: the engine runs every lab script, and a real-VM run (~15 min for Module 1)
    is cheap next to shipping a broken Start. Docs-only and UI-only PRs don't trigger it.
- Steps: enable `/dev/kvm` for everyone (udev rule), `snap install multipass`, let the runner user
  use the daemon socket, then `LabCycleVmTest` (all labs, or one).
- Failure reporting: `.github/scripts/vm-test-summary.py` writes one row per lab to the job summary.
  For a failing lab it shows the failing step (start / check before or after solve / reset) and
  the check items with their PASS/FAIL lines, which is what `LabCycleVmTest`'s assertion messages
  carry. The surefire reports and `~/.devlab-it/logs` are uploaded as an artifact (14 days).
- `timeout-minutes: 120`; `concurrency` cancels superseded PR runs.

## Risks
- Nested virtualization on hosted runners could be slow or flaky. Measure on the first runs; if a
  full run exceeds ~90 min, run labs in a matrix (one job per lab).
- The Ubuntu image download (~600 MB) happens on every run; acceptable at first.
