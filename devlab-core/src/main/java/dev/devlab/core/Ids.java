package dev.devlab.core;

import java.util.regex.Pattern;

/**
 * Strict patterns for identifiers that end up in file paths, remote paths and command arguments.
 * Everything that enters from a request, a CLI argument or a YAML file is checked here first, so a
 * value like {@code ../../etc} or {@code lab1; rm -rf /} can never reach the file system or a VM.
 */
public final class Ids {

  public static final Pattern LAB_ID = Pattern.compile("^\\d+\\.\\d+-[a-z0-9-]+$");
  public static final Pattern VM_NAME = Pattern.compile("^[a-z][a-z0-9-]{0,29}$");
  public static final Pattern SNAPSHOT_NAME = Pattern.compile("^[a-z][a-z0-9-]{0,29}$");

  private Ids() {}

  public static boolean isLabId(String s) {
    return s != null && LAB_ID.matcher(s).matches();
  }

  public static boolean isVmName(String s) {
    return s != null && VM_NAME.matcher(s).matches();
  }

  public static String requireLabId(String s) {
    if (!isLabId(s)) {
      throw new IllegalArgumentException("Invalid lab id: " + printable(s));
    }
    return s;
  }

  public static String requireVmName(String s) {
    if (!isVmName(s)) {
      throw new IllegalArgumentException("Invalid VM name: " + printable(s));
    }
    return s;
  }

  public static String requireSnapshotName(String s) {
    if (s == null || !SNAPSHOT_NAME.matcher(s).matches()) {
      throw new IllegalArgumentException("Invalid snapshot name: " + printable(s));
    }
    return s;
  }

  // Keeps hostile input from injecting control characters into logs and error messages.
  private static String printable(String s) {
    if (s == null) {
      return "<null>";
    }
    String clipped = s.length() > 64 ? s.substring(0, 64) + "..." : s;
    return '"' + clipped.replaceAll("\\p{Cntrl}", "?") + '"';
  }
}
