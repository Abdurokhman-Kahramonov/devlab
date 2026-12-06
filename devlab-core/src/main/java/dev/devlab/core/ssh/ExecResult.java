package dev.devlab.core.ssh;

/**
 * Result of a remote command. {@code exitCode} is -1 if it timed out or the exit code is unknown.
 */
public record ExecResult(int exitCode, String output, boolean timedOut) {

  public boolean ok() {
    return !timedOut && exitCode == 0;
  }
}
