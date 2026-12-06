package dev.devlab.core.ssh;

/** Quoting for the remote bash. */
public final class Shell {

  private Shell() {}

  /** Single-quotes a value so bash treats it as one literal word. */
  public static String quote(String value) {
    return "'" + value.replace("'", "'\"'\"'") + "'";
  }
}
