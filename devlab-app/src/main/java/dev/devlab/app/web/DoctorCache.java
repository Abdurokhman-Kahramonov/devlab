package dev.devlab.app.web;

import dev.devlab.core.doctor.DoctorReport;
import dev.devlab.core.engine.LabEngine;
import java.time.Duration;
import java.time.Instant;
import org.springframework.stereotype.Component;

/** Doctor runs Multipass commands (~1 s); pages reuse a recent result. */
@Component
public class DoctorCache {

  static final Duration TTL = Duration.ofSeconds(60);

  private final LabEngine engine;
  private DoctorReport report;
  private Instant at = Instant.MIN;

  public DoctorCache(LabEngine engine) {
    this.engine = engine;
  }

  public synchronized DoctorReport get() {
    if (report == null || Instant.now().isAfter(at.plus(TTL))) {
      return refresh();
    }
    return report;
  }

  public synchronized DoctorReport refresh() {
    report = engine.doctor();
    at = Instant.now();
    return report;
  }
}
