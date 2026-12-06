package dev.devlab.core.model;

import java.time.Instant;
import java.util.List;

/**
 * Result of running a lab's {@code check.sh}. {@code passed} is true only if the script exited 0
 * and printed at least one PASS and no FAIL lines.
 */
public record CheckReport(
    String labId, List<CheckItem> items, int exitCode, boolean passed, Instant finishedAt) {

  public CheckReport {
    items = List.copyOf(items);
  }
}
