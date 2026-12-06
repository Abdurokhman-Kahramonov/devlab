package dev.devlab.core.model;

public enum JobStatus {
  RUNNING,
  SUCCEEDED,
  FAILED;

  public boolean isDone() {
    return this != RUNNING;
  }
}
