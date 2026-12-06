package dev.devlab.cli;

/** Exit codes of the {@code devlab} command (documented in {@code devlab --help}). */
final class ExitCodes {

  static final int OK = 0;

  /** {@code check}: the lab is not solved yet; {@code doctor}/{@code lint}: problems found. */
  static final int NOT_PASSED = 1;

  /** Bad command line (picocli's default). */
  static final int USAGE = 2;

  /** The app could not be reached or started, or a job failed. */
  static final int APP_ERROR = 3;

  private ExitCodes() {}
}
