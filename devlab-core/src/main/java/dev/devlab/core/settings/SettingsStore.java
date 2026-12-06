package dev.devlab.core.settings;

import java.io.IOException;
import java.io.UncheckedIOException;
import java.nio.file.AtomicMoveNotSupportedException;
import java.nio.file.Files;
import java.nio.file.Path;
import java.nio.file.StandardCopyOption;
import java.util.function.Supplier;
import tools.jackson.core.JacksonException;
import tools.jackson.databind.DeserializationFeature;
import tools.jackson.dataformat.yaml.YAMLMapper;
import tools.jackson.dataformat.yaml.YAMLWriteFeature;

/**
 * Reads and writes {@code config.yaml}. A missing or damaged file means defaults: the profile the
 * doctor recommends for this machine, English.
 */
public final class SettingsStore {

  private final Path file;
  private final Supplier<String> recommendedProfile;
  private final YAMLMapper yaml =
      YAMLMapper.builder()
          .disable(DeserializationFeature.FAIL_ON_UNKNOWN_PROPERTIES)
          .disable(YAMLWriteFeature.WRITE_DOC_START_MARKER)
          .build();
  private Settings cached;

  public SettingsStore(Path file, Supplier<String> recommendedProfile) {
    this.file = file;
    this.recommendedProfile = recommendedProfile;
  }

  public synchronized Settings get() {
    if (cached == null) {
      cached = load();
    }
    return cached;
  }

  /** The effective VM profile: the saved choice, or the recommendation for this machine. */
  public String profile() {
    String p = get().profile();
    return p != null ? p : recommendedProfile.get();
  }

  public synchronized void save(Settings settings) {
    try {
      Files.createDirectories(file.getParent());
      Path tmp = Files.createTempFile(file.getParent(), "config", ".tmp");
      Files.writeString(tmp, yaml.writeValueAsString(settings));
      try {
        Files.move(tmp, file, StandardCopyOption.REPLACE_EXISTING, StandardCopyOption.ATOMIC_MOVE);
      } catch (AtomicMoveNotSupportedException e) {
        Files.move(tmp, file, StandardCopyOption.REPLACE_EXISTING);
      }
      cached = settings;
    } catch (IOException e) {
      throw new UncheckedIOException("Cannot save settings to " + file, e);
    }
  }

  private Settings load() {
    if (!Files.isRegularFile(file)) {
      return new Settings(null, "en");
    }
    try {
      Settings s = yaml.readValue(file.toFile(), Settings.class);
      return s == null ? new Settings(null, "en") : s;
    } catch (JacksonException e) {
      return new Settings(null, "en");
    }
  }
}
