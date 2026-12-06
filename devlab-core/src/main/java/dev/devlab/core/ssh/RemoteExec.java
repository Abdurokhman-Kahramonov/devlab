package dev.devlab.core.ssh;

import dev.devlab.core.engine.LogSink;
import java.time.Duration;

/**
 * Runs commands and copies files inside devlab VMs, as root (project.md rule 6: every remote
 * command goes through here). Callers build commands only from validated ids and constants and
 * quote anything else with {@link Shell#quote(String)}.
 */
public interface RemoteExec {

  /** Runs {@code command} via the VM's shell; output lines go to {@code log} as they arrive. */
  ExecResult exec(String vm, String command, Duration timeout, LogSink log);

  /**
   * Writes {@code content} to {@code remotePath} (parents created) with POSIX {@code permissions}.
   */
  void upload(String vm, String remotePath, byte[] content, int permissions);
}
