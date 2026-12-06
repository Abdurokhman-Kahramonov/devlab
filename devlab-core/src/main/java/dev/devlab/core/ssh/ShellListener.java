package dev.devlab.core.ssh;

/** Receives what an interactive shell prints, and when it ends. */
public interface ShellListener {

  void output(byte[] data);

  void closed(String reason);
}
