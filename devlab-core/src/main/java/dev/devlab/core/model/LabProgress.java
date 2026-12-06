package dev.devlab.core.model;

import java.time.Instant;

/** One lab's entry in {@code progress.json}. */
public record LabProgress(
    LabStatus status, Instant startedAt, Instant completedAt, int checks, int hintsUsed) {

  public static LabProgress notStarted() {
    return new LabProgress(LabStatus.NOT_STARTED, null, null, 0, 0);
  }
}
