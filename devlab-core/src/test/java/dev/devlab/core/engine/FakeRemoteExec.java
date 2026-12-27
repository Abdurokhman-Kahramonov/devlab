package dev.devlab.core.engine;

import dev.devlab.core.ssh.ExecResult;
import dev.devlab.core.ssh.RemoteExec;
import dev.devlab.core.ssh.SshException;
import java.nio.charset.StandardCharsets;
import java.time.Duration;
import java.util.ArrayList;
import java.util.HashSet;
import java.util.LinkedHashMap;
import java.util.List;
import java.util.Map;
import java.util.Set;

/** Records commands and uploads; answers commands containing a given text with a canned result. */
final class FakeRemoteExec implements RemoteExec {

  final List<String> commands = new ArrayList<>();
  final Map<String, String> uploads = new LinkedHashMap<>();
  private final Map<String, ExecResult> responses = new LinkedHashMap<>();

  /** Every upload in order, as {@code vm:path} (uploads keeps only the last per path). */
  final List<String> uploadLog = new ArrayList<>();

  /** VMs devlab can no longer log in to (e.g. a learner's firewall rule): every call throws. */
  final Set<String> unreachable = new HashSet<>();

  /** VMs where uploads work but running a command loses the connection (sshd restarted). */
  final Set<String> dropsOnExec = new HashSet<>();

  /** Commands containing a key throw its exception. */
  final Map<String, RuntimeException> failures = new LinkedHashMap<>();

  private void reach(String vm) {
    if (unreachable.contains(vm)) {
      throw new SshException("Could not connect to VM '" + vm + "'.");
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

  private final Map<String, java.util.Deque<Object>> inTurn = new LinkedHashMap<>();

  /** Each command containing the text gets the next answer (or exception); the last one stays. */
  FakeRemoteExec respondInTurn(String contains, Object... answers) {
    inTurn.put(contains, new java.util.ArrayDeque<>(List.of(answers)));
    return this;
  }

  FakeRemoteExec respond(String contains, int exit, String output) {
    return respond(contains, new ExecResult(exit, output, false));
  }

  @Override
  public ExecResult exec(String vm, String command, Duration timeout, LogSink log) {
    reach(vm);
    if (dropsOnExec.contains(vm)) {
      throw new SshException("Lost the SSH connection to VM '" + vm + "' while running a command.");
    }
    for (var e : failures.entrySet()) {
      if (command.contains(e.getKey())) {
        throw e.getValue();
      }
    }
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
    for (var e : inTurn.entrySet()) {
      if (command.contains(e.getKey())) {
        Object next = e.getValue().size() > 1 ? e.getValue().poll() : e.getValue().peek();
        if (next instanceof RuntimeException failure) {
          throw failure;
        }
        return new ExecResult(0, (String) next, false);
      }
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
    uploadLog.add(vm + ":" + remotePath);
    uploads.put(vm + ":" + remotePath, new String(content, StandardCharsets.UTF_8));
  }
}
