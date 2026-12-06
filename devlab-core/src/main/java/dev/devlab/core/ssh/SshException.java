package dev.devlab.core.ssh;

/** SSH to a VM failed. The message is learner-friendly; the cause has the details. */
public class SshException extends RuntimeException {

  public SshException(String message, Throwable cause) {
    super(message, cause);
  }

  public SshException(String message) {
    super(message);
  }
}
