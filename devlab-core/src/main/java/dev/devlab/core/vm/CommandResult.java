package dev.devlab.core.vm;

/** Outcome of an external command. {@code exitCode} is -1 when it timed out. */
public record CommandResult(int exitCode, String stdout, String stderr, boolean timedOut) {

  public boolean ok() {
    return !timedOut && exitCode == 0;
  }
}
