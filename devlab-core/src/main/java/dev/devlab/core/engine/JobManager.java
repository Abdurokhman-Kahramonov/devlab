package dev.devlab.core.engine;

import dev.devlab.core.DevlabHome;
import dev.devlab.core.labs.LabFormatException;
import dev.devlab.core.model.Job;
import dev.devlab.core.model.JobStatus;
import dev.devlab.core.model.JobType;
import dev.devlab.core.ssh.SshException;
import dev.devlab.core.vm.VmException;
import java.io.BufferedWriter;
import java.io.IOException;
import java.io.PrintWriter;
import java.io.StringWriter;
import java.nio.charset.StandardCharsets;
import java.nio.file.Files;
import java.nio.file.Path;
import java.security.SecureRandom;
import java.time.Clock;
import java.util.ArrayDeque;
import java.util.ArrayList;
import java.util.HexFormat;
import java.util.LinkedHashMap;
import java.util.List;
import java.util.Map;
import java.util.Optional;
import java.util.concurrent.CopyOnWriteArrayList;
import java.util.concurrent.ExecutorService;
import java.util.concurrent.Executors;
import java.util.concurrent.TimeUnit;

/**
 * Runs long operations in the background (project.md 8.6). Only one VM-changing job at a time; a
 * second one is refused with {@link JobBusyException}. Each job keeps its last {@value #MAX_LINES}
 * log lines in memory (for the UI) and its full log in {@code logs/<jobId>.log}, including stack
 * traces, which never reach the UI.
 */
public final class JobManager implements AutoCloseable {

  static final int MAX_LINES = 2000;
  static final int MAX_JOBS = 50;

  /** The job body. Returns a short success message for the learner. */
  @FunctionalInterface
  public interface Work {
    String run(LogSink log) throws Exception;
  }

  private final DevlabHome home;
  private final Clock clock;
  private final ExecutorService executor;
  private final SecureRandom random = new SecureRandom();
  private final Map<String, Record> jobs = new LinkedHashMap<>();
  private Record mutating;

  public JobManager(DevlabHome home, Clock clock) {
    this(
        home,
        clock,
        Executors.newFixedThreadPool(
            4, Thread.ofPlatform().name("devlab-job-", 0).daemon().factory()));
  }

  JobManager(DevlabHome home, Clock clock, ExecutorService executor) {
    this.home = home;
    this.clock = clock;
    this.executor = executor;
  }

  public synchronized Job submit(JobType type, String labId, Work work) {
    if (type.mutatesVms() && mutating != null && mutating.job.status() == JobStatus.RUNNING) {
      throw new JobBusyException(mutating.job);
    }
    String id = HexFormat.of().formatHex(randomBytes());
    Record r =
        new Record(
            new Job(id, labId, type, JobStatus.RUNNING, clock.instant(), null, null), openLog(id));
    jobs.put(id, r);
    trim();
    if (type.mutatesVms()) {
      mutating = r;
    }
    executor.execute(() -> runJob(r, work));
    return r.job;
  }

  public synchronized Optional<Job> job(String id) {
    return Optional.ofNullable(jobs.get(id)).map(r -> r.job);
  }

  /** The VM-changing job that is running now, if any. */
  public synchronized Optional<Job> running() {
    return Optional.ofNullable(mutating)
        .map(r -> r.job)
        .filter(j -> j.status() == JobStatus.RUNNING);
  }

  public synchronized List<String> lines(String id) {
    Record r = jobs.get(id);
    return r == null ? List.of() : new ArrayList<>(r.lines);
  }

  /** The job's lines from absolute line number {@code from} (0-based) on, at most what is kept. */
  public synchronized LogSlice lines(String id, long from) {
    Record r = jobs.get(id);
    if (r == null) {
      return new LogSlice(List.of(), Math.max(0, from));
    }
    long first = r.dropped;
    long end = first + r.lines.size();
    List<String> out = new ArrayList<>();
    long i = first;
    for (String line : r.lines) {
      if (i >= from) {
        out.add(line);
      }
      i++;
    }
    return new LogSlice(out, end);
  }

  /**
   * Replays the job's lines and then streams new ones. If the job is already done, {@code finished}
   * is called right away. Returns a handle to stop listening.
   */
  public AutoCloseable subscribe(String id, JobListener listener) {
    Record r;
    List<String> replay;
    synchronized (this) {
      r = jobs.get(id);
      if (r == null) {
        throw new IllegalArgumentException("Unknown job " + id);
      }
      replay = new ArrayList<>(r.lines);
      if (r.job.status() == JobStatus.RUNNING) {
        r.listeners.add(listener);
      }
    }
    replay.forEach(listener::line);
    synchronized (this) {
      if (r.job.status() != JobStatus.RUNNING) {
        listener.finished(r.job);
      }
    }
    return () -> r.listeners.remove(listener);
  }

  public Path logFile(String jobId) {
    return home.logsDir().resolve(jobId + ".log");
  }

  private void runJob(Record r, Work work) {
    LogSink sink = line -> append(r, line);
    JobStatus status;
    String message;
    try {
      message = work.run(sink);
      status = JobStatus.SUCCEEDED;
    } catch (Exception e) {
      status = JobStatus.FAILED;
      message = learnerMessage(e, logFile(r.job.id()));
      append(r, "ERROR: " + message);
      writeToFile(r, stackTrace(e));
    }
    Job done;
    synchronized (this) {
      done =
          new Job(
              r.job.id(),
              r.job.labId(),
              r.job.type(),
              status,
              r.job.startedAt(),
              clock.instant(),
              message);
      r.job = done;
    }
    closeLog(r);
    for (JobListener l : r.listeners) {
      l.finished(done);
    }
    r.listeners.clear();
  }

  static String learnerMessage(Throwable e, Path log) {
    if (e instanceof LearnerFacingException
        || e instanceof VmException
        || e instanceof SshException
        || e instanceof LabFormatException
        || e instanceof JobBusyException) {
      return e.getMessage();
    }
    return "Something went wrong. Details are in " + log;
  }

  private void append(Record r, String line) {
    synchronized (this) {
      if (r.lines.size() == MAX_LINES) {
        r.lines.removeFirst();
        r.dropped++;
      }
      r.lines.addLast(line);
    }
    writeToFile(r, line);
    for (JobListener l : r.listeners) {
      l.line(line);
    }
  }

  private byte[] randomBytes() {
    byte[] b = new byte[8];
    random.nextBytes(b);
    return b;
  }

  private BufferedWriter openLog(String id) {
    try {
      Files.createDirectories(home.logsDir());
      return Files.newBufferedWriter(logFile(id), StandardCharsets.UTF_8);
    } catch (IOException e) {
      return null; // logging to file is best-effort; the in-memory log still works
    }
  }

  private static void writeToFile(Record r, String text) {
    synchronized (r) {
      if (r.file == null) {
        return;
      }
      try {
        r.file.write(text);
        r.file.newLine();
        r.file.flush();
      } catch (IOException e) {
        r.file = null;
      }
    }
  }

  private static void closeLog(Record r) {
    synchronized (r) {
      if (r.file != null) {
        try {
          r.file.close();
        } catch (IOException ignored) {
          // nothing useful to do
        }
        r.file = null;
      }
    }
  }

  private static String stackTrace(Throwable e) {
    StringWriter sw = new StringWriter();
    e.printStackTrace(new PrintWriter(sw));
    return sw.toString();
  }

  private void trim() {
    var it = jobs.entrySet().iterator();
    while (jobs.size() > MAX_JOBS && it.hasNext()) {
      Record r = it.next().getValue();
      if (r.job.status() != JobStatus.RUNNING) {
        it.remove();
      }
    }
  }

  @Override
  public void close() {
    executor.shutdownNow();
    try {
      executor.awaitTermination(10, TimeUnit.SECONDS);
    } catch (InterruptedException e) {
      Thread.currentThread().interrupt();
    }
  }

  private static final class Record {
    volatile Job job;
    final ArrayDeque<String> lines = new ArrayDeque<>();
    long dropped;
    final List<JobListener> listeners = new CopyOnWriteArrayList<>();
    BufferedWriter file;

    Record(Job job, BufferedWriter file) {
      this.job = job;
      this.file = file;
    }
  }
}
