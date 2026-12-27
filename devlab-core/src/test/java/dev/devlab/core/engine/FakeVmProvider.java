package dev.devlab.core.engine;

import dev.devlab.core.model.VmSpec;
import dev.devlab.core.model.VmState;
import dev.devlab.core.model.VmStatus;
import dev.devlab.core.vm.ProviderInfo;
import dev.devlab.core.vm.VmException;
import dev.devlab.core.vm.VmProvider;
import java.nio.file.Path;
import java.util.ArrayList;
import java.util.HashSet;
import java.util.LinkedHashMap;
import java.util.List;
import java.util.Map;
import java.util.Optional;
import java.util.Set;

/** In-memory VMs that behave like Multipass: snapshots need a stopped VM, etc. */
final class FakeVmProvider implements VmProvider {

  final Map<String, VmStatus> vms = new LinkedHashMap<>();
  final Set<String> snapshots = new HashSet<>();
  final List<String> ops = new ArrayList<>();
  boolean snapshotsSupported = true;
  boolean snapshotsKnownUnsupported;
  RuntimeException launchFailure;

  /** The VM exists although launch failed: Multipass ran out of time waiting for cloud-init. */
  boolean launchFailureLeavesVm;

  /** Its state then. UNKNOWN only for the first question, as when Multipass is busy. */
  VmState stateAfterFailedLaunch = VmState.RUNNING;

  /** Called when a VM's disk is wiped (restore or delete); tests clear in-VM state with it. */
  java.util.function.Consumer<String> onWipe = name -> {};

  private int nextIp = 10;

  FakeVmProvider with(String name, VmState state) {
    vms.put(
        name, new VmStatus(name, state, state == VmState.RUNNING ? "10.0.0." + nextIp++ : null));
    return this;
  }

  @Override
  public synchronized List<VmStatus> list() {
    List<VmStatus> now = List.copyOf(vms.values());
    now.stream()
        .filter(v -> v.state() == VmState.UNKNOWN)
        .forEach(v -> with(v.name(), VmState.RUNNING));
    return now;
  }

  @Override
  public synchronized void launch(VmSpec spec, Path cloudInit, LogSink log) {
    ops.add("launch " + spec.name());
    if (launchFailure != null) {
      if (launchFailureLeavesVm) {
        with(spec.name(), stateAfterFailedLaunch);
      }
      throw launchFailure;
    }
    with(spec.name(), VmState.RUNNING);
  }

  @Override
  public synchronized void start(String name, LogSink log) {
    ops.add("start " + name);
    require(name);
    vms.put(name, new VmStatus(name, VmState.RUNNING, "10.0.0." + nextIp++));
  }

  @Override
  public synchronized void stop(String name, LogSink log) {
    ops.add("stop " + name);
    require(name);
    vms.put(name, new VmStatus(name, VmState.STOPPED, null));
  }

  @Override
  public synchronized void delete(String name, LogSink log) {
    ops.add("delete " + name);
    require(name);
    vms.remove(name);
    snapshots.removeIf(s -> s.startsWith(name + "."));
    onWipe.accept(name);
  }

  @Override
  public boolean supportsSnapshots() {
    return !snapshotsKnownUnsupported;
  }

  @Override
  public synchronized void snapshot(String name, String snapshot, LogSink log) {
    ops.add("snapshot " + name);
    if (!snapshotsSupported) {
      snapshotsKnownUnsupported = true;
      throw new VmException.SnapshotsUnsupported("not supported");
    }
    if (require(name).state() != VmState.STOPPED) {
      throw new VmException("VM must be stopped");
    }
    snapshots.add(name + "." + snapshot);
  }

  @Override
  public synchronized void restore(String name, String snapshot, LogSink log) {
    ops.add("restore " + name);
    if (require(name).state() != VmState.STOPPED) {
      throw new VmException("VM must be stopped");
    }
    if (!snapshots.contains(name + "." + snapshot)) {
      throw new VmException("snapshot does not exist");
    }
    onWipe.accept(name);
  }

  @Override
  public synchronized Optional<String> ipv4(String name) {
    return Optional.ofNullable(vms.get(name)).map(VmStatus::ipv4);
  }

  @Override
  public ProviderInfo info() {
    return new ProviderInfo("Fake", "1.17.0", "1.17.0", "fake", "/fake/multipass");
  }

  private VmStatus require(String name) {
    VmStatus s = vms.get(name);
    if (s == null) {
      throw new VmException.NotFound(name);
    }
    return s;
  }
}
