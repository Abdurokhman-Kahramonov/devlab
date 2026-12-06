package dev.devlab.core.vm;

import static org.assertj.core.api.Assertions.assertThat;

import java.nio.file.Path;
import java.time.Duration;
import java.util.List;
import java.util.concurrent.CopyOnWriteArrayList;
import org.junit.jupiter.api.Test;

/** Uses the JDK's own {@code java} launcher so the test is the same on every OS. */
class ProcessCommandRunnerTest {

  static final String JAVA = Path.of(System.getProperty("java.home"), "bin", "java").toString();
  final ProcessCommandRunner runner = new ProcessCommandRunner();

  @Test
  void capturesOutputAndExitCode() {
    List<String> lines = new CopyOnWriteArrayList<>();

    CommandResult r = runner.run(List.of(JAVA, "-version"), Duration.ofSeconds(30), lines::add);

    assertThat(r.exitCode()).isZero();
    assertThat(r.stderr()).contains("version");
    assertThat(lines).isNotEmpty();
  }

  @Test
  void nonZeroExit() {
    CommandResult r = runner.run(List.of(JAVA, "-no-such-option"), Duration.ofSeconds(30), l -> {});

    assertThat(r.ok()).isFalse();
    assertThat(r.timedOut()).isFalse();
  }

  @Test
  void stdin_isWrittenThenClosed() {
    String src = Path.of("src", "test", "resources", "Echo.java").toAbsolutePath().toString();

    CommandResult r =
        runner.run(
            List.of(JAVA, src),
            "#cloud-config\nusers: []\n".getBytes(java.nio.charset.StandardCharsets.UTF_8),
            Duration.ofSeconds(60),
            l -> {});

    assertThat(r.exitCode()).isZero();
    assertThat(r.stdout()).contains("#cloud-config").contains("users: []");
  }

  @Test
  void timeout_killsProcess() {
    // A single-file Java program that sleeps for a minute.
    String src = Path.of("src", "test", "resources", "Sleep.java").toAbsolutePath().toString();

    long start = System.nanoTime();
    CommandResult r = runner.run(List.of(JAVA, src), Duration.ofMillis(1500), l -> {});

    assertThat(r.timedOut()).isTrue();
    assertThat(Duration.ofNanos(System.nanoTime() - start)).isLessThan(Duration.ofSeconds(20));
  }
}
