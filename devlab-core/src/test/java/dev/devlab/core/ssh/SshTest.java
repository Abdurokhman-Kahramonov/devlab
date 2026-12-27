package dev.devlab.core.ssh;

import static org.assertj.core.api.Assertions.assertThat;
import static org.assertj.core.api.Assertions.assertThatThrownBy;

import dev.devlab.core.DevlabHome;
import dev.devlab.core.engine.LogSink;
import java.io.ByteArrayOutputStream;
import java.nio.charset.StandardCharsets;
import java.nio.file.Files;
import java.nio.file.Path;
import java.time.Duration;
import java.util.List;
import java.util.Optional;
import java.util.concurrent.CopyOnWriteArrayList;
import java.util.concurrent.CountDownLatch;
import java.util.concurrent.TimeUnit;
import org.apache.sshd.core.CoreModuleProperties;
import org.junit.jupiter.api.AfterEach;
import org.junit.jupiter.api.BeforeEach;
import org.junit.jupiter.api.Test;
import org.junit.jupiter.api.io.TempDir;

class SshTest {

  @TempDir Path tmp;
  DevlabHome home;
  SshKeyManager keys;
  TestSshServer server;
  SshClientService ssh;

  @BeforeEach
  void setUp() throws Exception {
    home = new DevlabHome(tmp.resolve("home")).ensureDirs();
    keys = new SshKeyManager(home);
    Files.createDirectories(tmp.resolve("vmfs"));
    server =
        new TestSshServer(tmp.resolve("hostkey1"), tmp.resolve("vmfs"), keys.keyPair().getPublic());
    ssh =
        new SshClientService(
            home,
            keys,
            vm -> vm.equals("lab1") ? Optional.of("127.0.0.1") : Optional.empty(),
            server.port(),
            Duration.ofSeconds(10));
  }

  @AfterEach
  void tearDown() throws Exception {
    ssh.close();
    server.close();
  }

  @Test
  void keyPair_isPersisted_andReloaded() {
    String line = keys.publicKeyLine();

    assertThat(line).startsWith("ssh-ed25519 ").endsWith(" devlab");
    assertThat(new SshKeyManager(home).publicKeyLine()).isEqualTo(line);
    assertThat(keys.privateKeyFile()).content().startsWith("-----BEGIN OPENSSH PRIVATE KEY-----");
  }

  @Test
  void exec_streamsLines_andReturnsExitCode() {
    List<String> lines = new CopyOnWriteArrayList<>();
    RemoteExec exec = new SshRemoteExec(ssh);

    ExecResult r =
        exec.exec("lab1", "echo PASS one\\nFAIL two", Duration.ofSeconds(10), lines::add);

    assertThat(r.exitCode()).isZero();
    assertThat(lines).containsExactly("PASS one", "FAIL two");
    assertThat(exec.exec("lab1", "exit 3", Duration.ofSeconds(10), LogSink.NONE).exitCode())
        .isEqualTo(3);
  }

  @Test
  void exec_timeout() {
    ExecResult r =
        new SshRemoteExec(ssh).exec("lab1", "sleep", Duration.ofMillis(800), LogSink.NONE);

    assertThat(r.timedOut()).isTrue();
    assertThat(r.ok()).isFalse();
  }

  @Test
  void exec_quietForLongerThanTheIdleTimeout_keepsItsConnection() {
    // MINA's own limit for a session without a message, 10 minutes, made short: for both sides.
    String idle = "org.apache.sshd.config." + CoreModuleProperties.IDLE_TIMEOUT.getName();
    CoreModuleProperties.IDLE_TIMEOUT.set(server.sshd, Duration.ofMinutes(1));
    System.setProperty(idle, "1000");
    try {
      ExecResult r =
          new SshRemoteExec(ssh).exec("lab1", "quiet 4000", Duration.ofSeconds(20), LogSink.NONE);

      assertThat(r).isEqualTo(new ExecResult(7, "", false));
    } finally {
      System.clearProperty(idle);
    }
  }

  @Test
  void upload_createsParents() throws Exception {
    new SshRemoteExec(ssh)
        .upload(
            "lab1",
            "/opt/devlab/run/1.1-x/check.sh",
            "#!/usr/bin/env bash\n".getBytes(StandardCharsets.UTF_8),
            0755);

    assertThat(tmp.resolve("vmfs/opt/devlab/run/1.1-x/check.sh"))
        .content()
        .isEqualTo("#!/usr/bin/env bash\n");
  }

  @Test
  void upload_rejectsRelativeAndTraversalPaths() {
    SshRemoteExec exec = new SshRemoteExec(ssh);

    assertThatThrownBy(() -> exec.upload("lab1", "opt/x", new byte[0], 0644))
        .isInstanceOf(IllegalArgumentException.class);
    assertThatThrownBy(() -> exec.upload("lab1", "/opt/../etc/passwd", new byte[0], 0644))
        .isInstanceOf(IllegalArgumentException.class);
  }

  @Test
  void hostKey_isPinned_andChangeIsRejected_untilForgotten() throws Exception {
    new SshRemoteExec(ssh).exec("lab1", "exit 0", Duration.ofSeconds(10), LogSink.NONE);
    assertThat(home.knownHostsDir().resolve("lab1")).exists();

    // Same VM name, different host key: what a man-in-the-middle (or a recreated VM) looks like.
    server.close();
    server =
        new TestSshServer(tmp.resolve("hostkey2"), tmp.resolve("vmfs"), keys.keyPair().getPublic());
    SshClientService other =
        new SshClientService(
            home, keys, vm -> Optional.of("127.0.0.1"), server.port(), Duration.ofSeconds(10));
    try {
      assertThatThrownBy(() ->
              new SshRemoteExec(other).exec("lab1", "exit 0", Duration.ofSeconds(10), LogSink.NONE))
          .isInstanceOf(SshException.class);

      other.forget("lab1");

      assertThat(
              new SshRemoteExec(other)
                  .exec("lab1", "exit 0", Duration.ofSeconds(10), LogSink.NONE)
                  .ok())
          .isTrue();
    } finally {
      other.close();
    }
  }

  @Test
  void noIp_givesFriendlyError() {
    assertThatThrownBy(() -> ssh.connect("lab2", "root"))
        .isInstanceOf(SshException.class)
        .hasMessageContaining("no IP address");
  }

  @Test
  void shell_roundTrip_andCloseNotification() throws Exception {
    ByteArrayOutputStream received = new ByteArrayOutputStream();
    CountDownLatch gotEcho = new CountDownLatch(1);
    CountDownLatch closed = new CountDownLatch(1);
    ShellListener listener =
        new ShellListener() {
          @Override
          public synchronized void output(byte[] data) {
            received.writeBytes(data);
            if (received.toString(StandardCharsets.UTF_8).contains("hello")) {
              gotEcho.countDown();
            }
          }

          @Override
          public void closed(String reason) {
            closed.countDown();
          }
        };

    ShellSession shell =
        new SshShellOpener(ssh, "learner").open("lab1", new ShellSize(80, 24), listener);
    shell.write("hello\n".getBytes(StandardCharsets.UTF_8));
    assertThat(gotEcho.await(10, TimeUnit.SECONDS)).isTrue();
    shell.resize(new ShellSize(100, 30));

    shell.write("exit\n".getBytes(StandardCharsets.UTF_8));
    assertThat(closed.await(10, TimeUnit.SECONDS)).isTrue();
    assertThat(shell.isOpen()).isFalse();
  }

  @Test
  void shellSize_isClamped() {
    assertThat(new ShellSize(1, 10_000)).isEqualTo(new ShellSize(20, 200));
  }

  @Test
  void shellQuote() {
    assertThat(Shell.quote("it's")).isEqualTo("'it'\"'\"'s'");
  }
}
