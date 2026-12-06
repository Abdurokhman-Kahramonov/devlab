package dev.devlab.core.labs;

import java.nio.file.Path;

/** A lab content file is missing, unreadable or invalid. */
public class LabFormatException extends RuntimeException {

  private final transient Path file;

  public LabFormatException(Path file, String message) {
    this(file, message, null);
  }

  public LabFormatException(Path file, String message, Throwable cause) {
    super(file + ": " + message, cause);
    this.file = file;
  }

  public Path file() {
    return file;
  }
}
