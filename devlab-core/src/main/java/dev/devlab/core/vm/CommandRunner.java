package dev.devlab.core.vm;

import dev.devlab.core.engine.LogSink;
import java.time.Duration;
import java.util.List;

/**
 * Runs a host program. Exists so {@link MultipassProvider} can be tested with canned output; the
 * only real implementation is {@link ProcessCommandRunner}.
 */
public interface CommandRunner {

  /**
   * @param command program and arguments, never a shell string
   * @param log receives stdout and stderr lines as they arrive ({@link LogSink#NONE} for JSON)
   */
  CommandResult run(List<String> command, Duration timeout, LogSink log);
}
