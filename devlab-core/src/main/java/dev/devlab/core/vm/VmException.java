package dev.devlab.core.vm;

/**
 * A VM operation failed. The message is written for the learner: what happened and what to do next.
 * Technical details (stderr) are in {@link #details()} for the log file.
 */
public class VmException extends RuntimeException {

  private final String details;

  public VmException(String message) {
    this(message, "");
  }

  public VmException(String message, String details) {
    super(message);
    this.details = details == null ? "" : details;
  }

  public String details() {
    return details;
  }

  /** Thrown when the VM driver can't take or restore snapshots; callers fall back to relaunch. */
  public static class SnapshotsUnsupported extends VmException {
    public SnapshotsUnsupported(String details) {
      super("This VM driver does not support snapshots.", details);
    }
  }

  public static class NotFound extends VmException {
    public NotFound(String vm) {
      super("VM '" + vm + "' does not exist.");
    }
  }
}
