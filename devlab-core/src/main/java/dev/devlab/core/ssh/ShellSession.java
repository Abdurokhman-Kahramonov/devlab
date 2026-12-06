package dev.devlab.core.ssh;

/** An interactive terminal (PTY) on a VM, logged in as the learner. */
public interface ShellSession extends AutoCloseable {

  /** Sends keystrokes. */
  void write(byte[] data);

  void resize(ShellSize size);

  boolean isOpen();

  @Override
  void close();
}
