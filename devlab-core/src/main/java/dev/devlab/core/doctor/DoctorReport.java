package dev.devlab.core.doctor;

import java.util.List;

public record DoctorReport(List<DoctorCheck> checks, String recommendedProfile) {

  public DoctorReport {
    checks = List.copyOf(checks);
  }

  /** FAIL items block starting labs; the UI then shows the setup page. */
  public boolean hasBlockingFailures() {
    return checks.stream().anyMatch(c -> c.level() == DoctorCheck.Level.FAIL);
  }
}
