package dev.devlab.core.vm;

import dev.devlab.core.engine.LogSink;
import java.time.Duration;
import java.util.ArrayList;
import java.util.LinkedHashMap;
import java.util.List;
import java.util.Map;

/** Returns canned results keyed by the arguments after the binary, and records every call. */
final class FakeCommandRunner implements CommandRunner {

  final List<List<String>> calls = new ArrayList<>();
  byte[] lastStdin;
  private final Map<String, CommandResult> responses = new LinkedHashMap<>();

  FakeCommandRunner on(String argsPrefix, CommandResult result) {
    responses.put(argsPrefix, result);
    return this;
  }

  FakeCommandRunner ok(String argsPrefix, String stdout) {
    return on(argsPrefix, new CommandResult(0, stdout, "", false));
  }

  FakeCommandRunner fail(String argsPrefix, String stderr) {
    return on(argsPrefix, new CommandResult(1, "", stderr, false));
  }

  @Override
  public CommandResult run(List<String> command, byte[] stdin, Duration timeout, LogSink log) {
    calls.add(command);
    lastStdin = stdin;
    String args = String.join(" ", command.subList(1, command.size()));
    return responses.entrySet().stream()
        .filter(e -> args.startsWith(e.getKey()))
        .map(Map.Entry::getValue)
        .findFirst()
        .orElse(new CommandResult(0, "", "", false));
  }

  List<String> lastArgs() {
    List<String> last = calls.getLast();
    return last.subList(1, last.size());
  }
}
