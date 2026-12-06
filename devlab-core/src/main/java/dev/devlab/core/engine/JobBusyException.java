package dev.devlab.core.engine;

import dev.devlab.core.model.Job;

/** Another VM-changing job is already running (becomes HTTP 409 in the web app). */
public class JobBusyException extends RuntimeException {

  private final transient Job running;

  public JobBusyException(Job running) {
    super(
        "Another operation is still running ("
            + running.type().name().toLowerCase(java.util.Locale.ROOT).replace('_', ' ')
            + (running.labId() == null ? "" : " " + running.labId())
            + "). Wait for it to finish.");
    this.running = running;
  }

  public Job running() {
    return running;
  }
}
