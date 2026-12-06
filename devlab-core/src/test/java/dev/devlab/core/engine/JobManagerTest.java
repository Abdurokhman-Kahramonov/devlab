package dev.devlab.core.engine;

import static org.assertj.core.api.Assertions.assertThat;
import static org.assertj.core.api.Assertions.assertThatThrownBy;

import dev.devlab.core.DevlabHome;
import dev.devlab.core.model.Job;
import dev.devlab.core.model.JobStatus;
import dev.devlab.core.model.JobType;
import dev.devlab.core.vm.VmException;
import java.nio.file.Path;
import java.time.Clock;
import java.util.List;
import java.util.concurrent.CompletableFuture;
import java.util.concurrent.CopyOnWriteArrayList;
import java.util.concurrent.CountDownLatch;
import java.util.concurrent.TimeUnit;
import org.junit.jupiter.api.AfterEach;
import org.junit.jupiter.api.Test;
import org.junit.jupiter.api.io.TempDir;

class JobManagerTest {

  @TempDir Path dir;
  JobManager jobs;

  JobManager jobs() {
    jobs = new JobManager(new DevlabHome(dir), Clock.systemUTC());
    return jobs;
  }

  @AfterEach
  void close() {
    jobs.close();
  }

  static Job await(JobManager jobs, String id) {
    CompletableFuture<Job> done = new CompletableFuture<>();
    try (AutoCloseable sub =
        jobs.subscribe(
            id,
            new JobListener() {
              @Override
              public void line(String line) {}

              @Override
              public void finished(Job job) {
                done.complete(job);
              }
            })) {
      return done.get(10, TimeUnit.SECONDS);
    } catch (Exception e) {
      throw new AssertionError(e);
    }
  }

  @Test
  void successfulJob_keepsLinesAndMessage_andWritesLogFile() throws Exception {
    JobManager jm = jobs();

    Job job =
        jm.submit(
            JobType.START,
            "1.1-x",
            log -> {
              log.line("one");
              log.line("two");
              return "Lab is ready";
            });
    Job done = await(jm, job.id());

    assertThat(done.status()).isEqualTo(JobStatus.SUCCEEDED);
    assertThat(done.message()).isEqualTo("Lab is ready");
    assertThat(jm.lines(job.id())).containsExactly("one", "two");
    assertThat(jm.logFile(job.id())).content().contains("one").contains("two");
  }

  @Test
  void secondMutatingJob_isRefused_whileFirstRuns() throws Exception {
    JobManager jm = jobs();
    CountDownLatch release = new CountDownLatch(1);
    Job first =
        jm.submit(
            JobType.START,
            "1.1-x",
            log -> {
              release.await(10, TimeUnit.SECONDS);
              return "ok";
            });

    assertThatThrownBy(() -> jm.submit(JobType.RESET, "1.1-x", log -> "ok"))
        .isInstanceOf(JobBusyException.class)
        .satisfies(e -> assertThat(((JobBusyException) e).running().id()).isEqualTo(first.id()));
    assertThat(jm.running()).map(Job::id).contains(first.id());

    release.countDown();
    await(jm, first.id());
    assertThat(jm.running()).isEmpty();
    Job next = jm.submit(JobType.STOP_ALL, null, log -> "ok");
    assertThat(await(jm, next.id()).status()).isEqualTo(JobStatus.SUCCEEDED);
  }

  @Test
  void failure_withFriendlyException_showsItsMessage_stackTraceOnlyInFile() throws Exception {
    JobManager jm = jobs();

    Job job =
        jm.submit(
            JobType.START,
            "1.1-x",
            log -> {
              throw new VmException("Multipass is not running.", "socket error");
            });
    Job done = await(jm, job.id());

    assertThat(done.status()).isEqualTo(JobStatus.FAILED);
    assertThat(done.message()).isEqualTo("Multipass is not running.");
    assertThat(jm.lines(job.id())).containsExactly("ERROR: Multipass is not running.");
    assertThat(jm.logFile(job.id())).content().contains("at dev.devlab");
  }

  @Test
  void failure_withUnexpectedException_hidesDetails() {
    JobManager jm = jobs();

    Job job =
        jm.submit(
            JobType.START,
            "1.1-x",
            log -> {
              throw new NullPointerException("secret internals");
            });
    Job done = await(jm, job.id());

    assertThat(done.message())
        .startsWith("Something went wrong")
        .doesNotContain("secret internals");
  }

  @Test
  void subscriber_getsReplayThenLiveLines() throws Exception {
    JobManager jm = jobs();
    CountDownLatch firstWritten = new CountDownLatch(1);
    CountDownLatch subscribed = new CountDownLatch(1);
    Job job =
        jm.submit(
            JobType.START,
            "1.1-x",
            log -> {
              log.line("early");
              firstWritten.countDown();
              subscribed.await(10, TimeUnit.SECONDS);
              log.line("late");
              return "ok";
            });
    firstWritten.await(10, TimeUnit.SECONDS);
    List<String> seen = new CopyOnWriteArrayList<>();
    CompletableFuture<Job> done = new CompletableFuture<>();
    jm.subscribe(
        job.id(),
        new JobListener() {
          @Override
          public void line(String line) {
            seen.add(line);
          }

          @Override
          public void finished(Job j) {
            done.complete(j);
          }
        });
    subscribed.countDown();

    done.get(10, TimeUnit.SECONDS);
    assertThat(seen).containsExactly("early", "late");
  }

  @Test
  void ringBuffer_keepsLastLines() {
    JobManager jm = jobs();

    Job job =
        jm.submit(
            JobType.START,
            "1.1-x",
            log -> {
              for (int i = 0; i < JobManager.MAX_LINES + 10; i++) {
                log.line("line " + i);
              }
              return "ok";
            });
    await(jm, job.id());

    List<String> lines = jm.lines(job.id());
    assertThat(lines).hasSize(JobManager.MAX_LINES);
    assertThat(lines.getFirst()).isEqualTo("line 10");

    // Offsets are absolute: the 10 dropped lines still count.
    LogSlice fromStart = jm.lines(job.id(), 0);
    assertThat(fromStart.lines().getFirst()).isEqualTo("line 10");
    assertThat(fromStart.next()).isEqualTo(10 + lines.size());
    LogSlice tail = jm.lines(job.id(), JobManager.MAX_LINES + 5);
    assertThat(tail.lines().getFirst()).isEqualTo("line " + (JobManager.MAX_LINES + 5));
    assertThat(jm.lines(job.id(), fromStart.next()).lines()).isEmpty();
  }

  @Test
  void linesFrom_pollsOnlyNewLines() {
    JobManager jm = jobs();
    Job job =
        jm.submit(
            JobType.START,
            "1.1-x",
            log -> {
              log.line("a");
              log.line("b");
              return "ok";
            });
    await(jm, job.id());

    LogSlice all = jm.lines(job.id(), 0);
    assertThat(all.lines()).startsWith("a", "b");
    LogSlice rest = jm.lines(job.id(), 1);
    assertThat(rest.lines().getFirst()).isEqualTo("b");
    assertThat(rest.next()).isEqualTo(all.next());
    assertThat(jm.lines("nope", 3)).isEqualTo(new LogSlice(List.of(), 3));
  }

  @Test
  void unknownJob() {
    JobManager jm = jobs();

    assertThat(jm.job("nope")).isEmpty();
    assertThatThrownBy(() -> jm.subscribe("nope", null))
        .isInstanceOf(IllegalArgumentException.class);
  }
}
