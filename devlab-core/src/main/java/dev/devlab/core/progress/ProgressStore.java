package dev.devlab.core.progress;

import dev.devlab.core.model.LabProgress;
import dev.devlab.core.model.LabStatus;
import java.io.IOException;
import java.io.UncheckedIOException;
import java.nio.file.AtomicMoveNotSupportedException;
import java.nio.file.Files;
import java.nio.file.Path;
import java.nio.file.StandardCopyOption;
import java.time.Clock;
import java.time.Instant;
import java.util.Map;
import java.util.Optional;
import java.util.TreeMap;
import tools.jackson.core.JacksonException;
import tools.jackson.databind.DeserializationFeature;
import tools.jackson.databind.SerializationFeature;
import tools.jackson.databind.json.JsonMapper;

/**
 * The learner's progress in {@code ~/.devlab/progress.json} (project.md 8.8). Every change is
 * written atomically (temp file + rename). A damaged file is moved aside and the app starts with
 * empty progress and a warning, instead of refusing to start.
 */
public final class ProgressStore {

  public static final int VERSION = 1;

  record ProgressFile(int version, Map<String, LabProgress> labs) {}

  private final Path file;
  private final Clock clock;
  private final JsonMapper json =
      JsonMapper.builder()
          .enable(SerializationFeature.INDENT_OUTPUT)
          .disable(DeserializationFeature.FAIL_ON_UNKNOWN_PROPERTIES)
          .build();
  private final Map<String, LabProgress> labs = new TreeMap<>();
  private String warning;

  public ProgressStore(Path file, Clock clock) {
    this.file = file;
    this.clock = clock;
    load();
  }

  /** Set when the file was damaged at startup; the UI shows it once. */
  public synchronized Optional<String> loadWarning() {
    return Optional.ofNullable(warning);
  }

  public synchronized LabProgress get(String labId) {
    return labs.getOrDefault(labId, LabProgress.notStarted());
  }

  public synchronized Map<String, LabProgress> all() {
    return Map.copyOf(labs);
  }

  public synchronized void markStarted(String labId) {
    LabProgress p = get(labId);
    LabStatus status =
        p.status() == LabStatus.COMPLETED ? LabStatus.COMPLETED : LabStatus.IN_PROGRESS;
    Instant started = p.startedAt() == null ? clock.instant() : p.startedAt();
    put(labId, new LabProgress(status, started, p.completedAt(), p.checks(), p.hintsUsed()));
  }

  /** Counts a check run; the first passing check marks the lab completed. */
  public synchronized void recordCheck(String labId, boolean passed) {
    LabProgress p = get(labId);
    Instant now = clock.instant();
    LabStatus status =
        passed
            ? LabStatus.COMPLETED
            : (p.status() == LabStatus.NOT_STARTED ? LabStatus.IN_PROGRESS : p.status());
    Instant completed = passed && p.completedAt() == null ? now : p.completedAt();
    Instant started = p.startedAt() == null ? now : p.startedAt();
    put(labId, new LabProgress(status, started, completed, p.checks() + 1, p.hintsUsed()));
  }

  /** Records that hint number {@code index} (1-based) was opened. */
  public synchronized void recordHint(String labId, int index) {
    LabProgress p = get(labId);
    if (index > p.hintsUsed()) {
      put(labId, new LabProgress(p.status(), p.startedAt(), p.completedAt(), p.checks(), index));
    }
  }

  private void put(String labId, LabProgress progress) {
    labs.put(labId, progress);
    save();
  }

  private void load() {
    if (!Files.exists(file)) {
      return;
    }
    try {
      ProgressFile pf = json.readValue(file.toFile(), ProgressFile.class);
      if (pf == null || pf.version() != VERSION || pf.labs() == null) {
        throw new IllegalStateException("unsupported progress file version");
      }
      pf.labs()
          .forEach((id, p) -> {
            if (p != null && p.status() != null) {
              labs.put(id, p);
            }
          });
    } catch (JacksonException | IllegalStateException e) {
      Path backup = file.resolveSibling(file.getFileName() + ".damaged-" + clock.millis());
      try {
        Files.move(file, backup, StandardCopyOption.REPLACE_EXISTING);
      } catch (IOException moveFailed) {
        backup = file;
      }
      labs.clear();
      warning =
          "Your progress file was damaged and could not be read. devlab started with empty progress; the old file was saved as "
              + backup
              + ".";
    }
  }

  private void save() {
    try {
      Files.createDirectories(file.getParent());
      Path tmp = Files.createTempFile(file.getParent(), "progress", ".tmp");
      json.writeValue(tmp.toFile(), new ProgressFile(VERSION, new TreeMap<>(labs)));
      try {
        Files.move(tmp, file, StandardCopyOption.REPLACE_EXISTING, StandardCopyOption.ATOMIC_MOVE);
      } catch (AtomicMoveNotSupportedException e) {
        Files.move(tmp, file, StandardCopyOption.REPLACE_EXISTING);
      }
    } catch (IOException e) {
      throw new UncheckedIOException("Cannot save progress to " + file, e);
    }
  }
}
