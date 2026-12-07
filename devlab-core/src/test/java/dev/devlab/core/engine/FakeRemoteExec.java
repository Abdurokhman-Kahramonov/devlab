package dev.devlab.core.engine;

import dev.devlab.core.ssh.ExecResult;
import dev.devlab.core.ssh.RemoteExec;
import java.nio.charset.StandardCharsets;
import java.time.Duration;
import java.util.ArrayList;
import java.util.LinkedHashMap;
import java.util.List;
import java.util.Map;

/** Records commands and uploads; answers commands containing a given text with a canned result. */
final class FakeRemoteExec implements RemoteExec {

  final List<String> commands = new ArrayList<>();
  final Map<String, String> uploads = new LinkedHashMap<>();
  private final Map<String, ExecResult> responses = new LinkedHashMap<>();

  /** VMs devlab can no longer log in to (e.g. a learner's firewall rule): every call throws. */
  final java.util.Set<String> unreachable = new java.util.HashSet<>();

  private void reach(String vm) {
    if (unreachable.contains(vm)) {
      throw new dev.devlab.core.ssh.SshException("Could not connect to VM '" + vm + "'.");
    }
  }

  FakeRemoteExec respond(String contains, ExecResult result) {
    responses.put(contains, result);
    return this;
  }

  private String blockOn;
  private java.util.concurrent.CountDownLatch entered;
  private java.util.concurrent.CountDownLatch release;

  /** Commands containing {@code contains} signal {@code entered} and wait for {@code release}. */
  FakeRemoteExec block(
      String contains,
      java.util.concurrent.CountDownLatch entered,
      java.util.concurrent.CountDownLatch release) {
    this.blockOn = contains;
    this.entered = entered;
    this.release = release;
    return this;
  }

  FakeRemoteExec respond(String contains, int exit, String output) {
    return respond(contains, new ExecResult(exit, output, false));
  }

  @Override
  public ExecResult exec(String vm, String command, Duration timeout, LogSink log) {
    reach(vm);
    if (blockOn != null && command.contains(blockOn)) {
      entered.countDown();
      try {
        release.await(10, java.util.concurrent.TimeUnit.SECONDS);
      } catch (InterruptedException e) {
        Thread.currentThread().interrupt();
      }
    }
    synchronized (this) {
      return answer(vm, command, log);
    }
  }

  private ExecResult answer(String vm, String command, LogSink log) {
    commands.add(vm + ": " + command);
    if (command.startsWith("cat " + DefaultLabEngine.LAB_MARKER)) {
      return new ExecResult(
          0, uploads.getOrDefault(vm + ":" + DefaultLabEngine.LAB_MARKER, ""), false);
    }
    for (var e : responses.entrySet()) {
      if (command.contains(e.getKey())) {
        e.getValue().output().lines().forEach(log::line);
        return e.getValue();
      }
    }
    return new ExecResult(0, "", false);
  }

  @Override
  public synchronized void upload(String vm, String remotePath, byte[] content, int permissions) {
    reach(vm);
    uploads.put(vm + ":" + remotePath, new String(content, StandardCharsets.UTF_8));
  }
}
