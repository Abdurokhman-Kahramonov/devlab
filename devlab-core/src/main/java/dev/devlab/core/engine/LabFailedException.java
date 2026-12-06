package dev.devlab.core.engine;

/** A lab step failed in a way the learner should read (setup script error, timeout...). */
public class LabFailedException extends RuntimeException implements LearnerFacingException {

  public LabFailedException(String message) {
    super(message);
  }
}
