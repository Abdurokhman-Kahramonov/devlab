package dev.devlab.core.ssh;

/** Opens learner terminals. Interface so the engine and web layer can be tested without SSH. */
public interface ShellOpener {

  ShellSession open(String vm, ShellSize size, ShellListener listener);
}
