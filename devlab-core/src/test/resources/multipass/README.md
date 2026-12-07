# Multipass output fixtures

- `*-real-*.json`, `version.json`, `list-empty.json`: **captured** from Multipass 1.17.0+win, HCS
  driver, Windows 11 Pro (2026-12-06).
- `list.json`: hand-written in the same format to cover running VMs, several IPs, and
  VMs devlab must ignore. Replace with captures from a running VM when convenient.
- devlab no longer calls `multipass info` (it logs in to the VM and times out right after a start); IPs come from `list`.
