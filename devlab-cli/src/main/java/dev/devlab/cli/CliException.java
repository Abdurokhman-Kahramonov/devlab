package dev.devlab.cli;

/** A failure the CLI reports as one friendly line (no stack trace), with an exit code. */
class CliException extends RuntimeException {

  private final int exitCode;

  CliException(String message) {
    this(message, ExitCodes.APP_ERROR);
  }

  CliException(String message, int exitCode) {
    super(message);
    this.exitCode = exitCode;
  }

  int exitCode() {
    return exitCode;
  }
}
