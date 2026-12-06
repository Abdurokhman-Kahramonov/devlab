package dev.devlab.core.progress;

import static org.assertj.core.api.Assertions.assertThat;

import dev.devlab.core.model.LabProgress;
import dev.devlab.core.model.LabStatus;
import java.nio.file.Files;
import java.nio.file.Path;
import java.time.Clock;
import java.time.Instant;
import java.time.ZoneOffset;
import java.util.stream.Stream;
import org.junit.jupiter.api.Test;
import org.junit.jupiter.api.io.TempDir;

class ProgressStoreTest {

  @TempDir Path dir;
  final Clock clock = Clock.fixed(Instant.parse("2026-12-06T10:00:00Z"), ZoneOffset.UTC);

  Path file() {
    return dir.resolve("progress.json");
  }

  @Test
  void unknownLab_isNotStarted() {
    assertThat(new ProgressStore(file(), clock).get("1.1-x").status())
        .isEqualTo(LabStatus.NOT_STARTED);
  }

  @Test
  void lifecycle_isPersisted() {
    ProgressStore store = new ProgressStore(file(), clock);
    store.markStarted("1.1-x");
    store.recordHint("1.1-x", 2);
    store.recordHint("1.1-x", 1);
    store.recordCheck("1.1-x", false);
    store.recordCheck("1.1-x", true);
    store.markStarted("1.1-x"); // restarting a completed lab keeps it completed

    LabProgress p = new ProgressStore(file(), clock).get("1.1-x");

    assertThat(p.status()).isEqualTo(LabStatus.COMPLETED);
    assertThat(p.checks()).isEqualTo(2);
    assertThat(p.hintsUsed()).isEqualTo(2);
    assertThat(p.startedAt()).isEqualTo(clock.instant());
    assertThat(p.completedAt()).isEqualTo(clock.instant());
    assertThat(file()).content().contains("\"version\" : 1").contains("2026-12-06T10:00:00Z");
  }

  @Test
  void noTempFilesLeftBehind() throws Exception {
    new ProgressStore(file(), clock).markStarted("1.1-x");

    try (Stream<Path> files = Files.list(dir)) {
      assertThat(files).containsExactly(file());
    }
  }

  @Test
  void damagedFile_isMovedAside_withWarning() throws Exception {
    Files.writeString(file(), "{ not json");

    ProgressStore store = new ProgressStore(file(), clock);

    assertThat(store.all()).isEmpty();
    assertThat(store.loadWarning()).hasValueSatisfying(w -> assertThat(w).contains("damaged"));
    try (Stream<Path> files = Files.list(dir)) {
      assertThat(files)
          .anySatisfy(
              p -> assertThat(p.getFileName().toString()).startsWith("progress.json.damaged-"));
    }
    store.markStarted("1.1-x");
    assertThat(new ProgressStore(file(), clock).loadWarning()).isEmpty();
  }

  @Test
  void futureVersion_isTreatedAsDamaged() throws Exception {
    Files.writeString(file(), "{\"version\": 9, \"labs\": {}}");

    assertThat(new ProgressStore(file(), clock).loadWarning()).isPresent();
  }
}
