package dev.devlab.core;

import static org.assertj.core.api.Assertions.assertThat;

import dev.devlab.core.engine.JobListener;
import dev.devlab.core.model.CheckReport;
import dev.devlab.core.model.Job;
import dev.devlab.core.model.JobStatus;
import dev.devlab.core.model.Lab;
import dev.devlab.core.ssh.ExecResult;
import java.nio.file.Files;
import java.nio.file.Path;
import java.time.Duration;
import java.util.concurrent.CompletableFuture;
import java.util.concurrent.TimeUnit;
import java.util.stream.Stream;
import org.junit.jupiter.api.AfterAll;
import org.junit.jupiter.api.BeforeAll;
import org.junit.jupiter.api.Tag;
import org.junit.jupiter.params.ParameterizedTest;
import org.junit.jupiter.params.provider.MethodSource;

/**
 * The real thing, with Multipass VMs: for every lab, start → check FAILS → solution/solve.sh →
 * check PASSES → reset → check FAILS again (project.md 6.5, decision D5). Excluded from the normal
 * build; run with {@code ./mvnw -Pvm-tests -pl devlab-core test -Dtest=LabCycleVmTest}. Limit to
 * one lab with {@code -Ddevlab.it.lab=0.1-hello}. Uses its own data folder ({@code ~/.devlab-it})
 * so it never touches the learner's progress.
 */
@Tag("vm")
class LabCycleVmTest {

  static DevlabCore core;

  @BeforeAll
  static void setUp() {
    Path home =
        Path.of(
            System.getProperty(
                "devlab.it.home",
                Path.of(System.getProperty("user.home"), ".devlab-it").toString()));
    ContentDirs content =
        ContentDirs.locate(Path.of(""))
            .orElseThrow(() -> new IllegalStateException("run from inside the repository"));
    core = DevlabCore.create(new DevlabHome(home), content, () -> "lite");
  }

  @AfterAll
  static void tearDown() {
    if (core != null) {
      Job stop = core.engine().stopAll();
      await(stop, Duration.ofMinutes(5));
      core.close();
    }
  }

  static Stream<String> labs() {
    String only = System.getProperty("devlab.it.lab");
    ContentDirs content = ContentDirs.locate(Path.of("")).orElseThrow();
    var repo = new dev.devlab.core.labs.LabRepository(content, new dev.devlab.core.labs.Yaml());
    return repo.labs().stream()
        .map(Lab::id)
        .filter(id -> only == null || only.isBlank() || id.equals(only));
  }

  @ParameterizedTest(name = "{0}")
  @MethodSource("labs")
  void fullCycle(String labId) throws Exception {
    Job started = await(core.engine().start(labId), Duration.ofMinutes(30));
    assertThat(started.status()).as("start: " + started.message()).isEqualTo(JobStatus.SUCCEEDED);

    CheckReport before = core.engine().check(labId);
    assertThat(before.passed()).as("check must FAIL before solving: " + before.items()).isFalse();

    solve(labId);
    CheckReport after = core.engine().check(labId);
    assertThat(after.passed()).as("check must PASS after solve.sh: " + after.items()).isTrue();

    Job reset = await(core.engine().reset(labId), Duration.ofMinutes(30));
    assertThat(reset.status()).as("reset: " + reset.message()).isEqualTo(JobStatus.SUCCEEDED);
    CheckReport afterReset = core.engine().check(labId);
    assertThat(afterReset.passed())
        .as("check must FAIL after reset: " + afterReset.items())
        .isFalse();
  }

  private static void solve(String labId) throws Exception {
    Lab lab = core.labs().find(labId).orElseThrow();
    String vm = lab.definition().check().on();
    String remotePath = "/opt/devlab/run/" + labId + "/solve.sh";
    core.remote()
        .upload(vm, remotePath, Files.readAllBytes(lab.dir().resolve("solution/solve.sh")), 0700);
    ExecResult r =
        core.remote()
            .exec(
                vm,
                "bash " + remotePath,
                Duration.ofMinutes(10),
                line -> System.out.println("[solve] " + line));
    assertThat(r.ok()).as("solve.sh failed: " + r.output()).isTrue();
  }

  static Job await(Job job, Duration timeout) {
    CompletableFuture<Job> done = new CompletableFuture<>();
    try (AutoCloseable sub =
        core.engine()
            .jobs()
            .subscribe(
                job.id(),
                new JobListener() {
                  @Override
                  public void line(String line) {
                    System.out.println("[" + job.type() + "] " + line);
                  }

                  @Override
                  public void finished(Job j) {
                    done.complete(j);
                  }
                })) {
      return done.get(timeout.toSeconds(), TimeUnit.SECONDS);
    } catch (Exception e) {
      throw new AssertionError("Job " + job.type() + " did not finish", e);
    }
  }
}
