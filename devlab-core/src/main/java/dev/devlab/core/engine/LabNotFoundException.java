package dev.devlab.core.engine;

/** No lab (or hint) with that id. */
public class LabNotFoundException extends RuntimeException implements LearnerFacingException {

  public LabNotFoundException(String what) {
    super(what + " was not found.");
  }
}
