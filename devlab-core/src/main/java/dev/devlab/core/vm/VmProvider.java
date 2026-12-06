package dev.devlab.core.vm;

import dev.devlab.core.engine.LogSink;
import dev.devlab.core.model.VmSpec;
import dev.devlab.core.model.VmStatus;
import java.nio.file.Path;
import java.util.List;
import java.util.Optional;

/**
 * Manages devlab's VMs. All names are plain ({@code lab1}); the provider maps them to its own
 * naming ({@code devlab-lab1}) and never sees or touches the user's other VMs. Every method throws
 * {@link VmException} with a learner-friendly message on failure.
 */
public interface VmProvider {

  /** devlab VMs only. */
  List<VmStatus> list();

  default Optional<VmStatus> status(String name) {
    return list().stream().filter(v -> v.name().equals(name)).findFirst();
  }

  void launch(VmSpec spec, Path cloudInit, LogSink log);

  void start(String name, LogSink log);

  void stop(String name, LogSink log);

  /** Delete and purge. */
  void delete(String name, LogSink log);

  /**
   * True unless a snapshot operation has already failed because the driver lacks support. Callers
   * must still handle {@link VmException.SnapshotsUnsupported}.
   */
  boolean supportsSnapshots();

  /** The VM must be stopped. */
  void snapshot(String name, String snapshot, LogSink log);

  /** The VM must be stopped. Discards the VM's current state. */
  void restore(String name, String snapshot, LogSink log);

  Optional<String> ipv4(String name);

  ProviderInfo info();
}
