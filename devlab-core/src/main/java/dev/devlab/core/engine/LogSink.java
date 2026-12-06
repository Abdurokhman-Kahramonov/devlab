package dev.devlab.core.engine;

/** Receives log lines from long operations (Multipass, SSH, scripts) as they happen. */
@FunctionalInterface
public interface LogSink {

  LogSink NONE = line -> {};

  void line(String line);

  default LogSink prefixed(String prefix) {
    return line -> line(prefix + line);
  }
}
