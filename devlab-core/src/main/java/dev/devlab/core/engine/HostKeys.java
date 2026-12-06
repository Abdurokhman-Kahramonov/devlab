package dev.devlab.core.engine;

/** Lets the engine drop a VM's pinned SSH host key after recreating it. */
@FunctionalInterface
public interface HostKeys {

  void forget(String vm);
}
