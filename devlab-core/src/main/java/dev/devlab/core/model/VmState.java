package dev.devlab.core.model;

public enum VmState {
  RUNNING,
  STOPPED,
  STARTING,
  SUSPENDED,
  DELETED,
  UNKNOWN;

  /** Maps Multipass state strings ("Running", "Stopped", ...) to our enum. */
  public static VmState fromMultipass(String s) {
    if (s == null) {
      return UNKNOWN;
    }
    return switch (s.trim().toLowerCase(java.util.Locale.ROOT)) {
      case "running" -> RUNNING;
      case "stopped", "off" -> STOPPED;
      case "starting", "restarting", "delayed shutdown" -> STARTING;
      case "suspended", "suspending" -> SUSPENDED;
      case "deleted" -> DELETED;
      default -> UNKNOWN;
    };
  }
}
