package dev.devlab.core.model;

public enum JobType {
  START(true),
  RESET(true),
  STOP_ALL(true),
  DELETE_ALL(true);

  private final boolean mutatesVms;

  JobType(boolean mutatesVms) {
    this.mutatesVms = mutatesVms;
  }

  /** Only one VM-mutating job may run at a time (project.md 8.6). */
  public boolean mutatesVms() {
    return mutatesVms;
  }
}
