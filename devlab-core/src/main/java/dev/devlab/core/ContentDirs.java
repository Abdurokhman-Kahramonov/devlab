package dev.devlab.core;

import java.nio.file.Files;
import java.nio.file.Path;
import java.util.Optional;

/**
 * Where lab content lives: {@code labs/}, {@code vms/} and {@code vm-lib/} under one root. In
 * development that is the repository root; in an installed app it is the bundled content folder.
 * Override with the system property {@code devlab.content-dir}.
 */
public record ContentDirs(Path root) {

  public static final String PROPERTY = "devlab.content-dir";

  public ContentDirs {
    root = root.toAbsolutePath().normalize();
  }

  public Path labs() {
    return root.resolve("labs");
  }

  public Path vms() {
    return root.resolve("vms");
  }

  public Path vmLib() {
    return root.resolve("vm-lib");
  }

  /**
   * Resolves the content root: the {@code devlab.content-dir} property if set, otherwise the first
   * folder at or above {@code start} that contains {@code labs/course.yaml}.
   */
  public static Optional<ContentDirs> locate(Path start) {
    String override = System.getProperty(PROPERTY);
    if (override != null && !override.isBlank()) {
      return Optional.of(new ContentDirs(Path.of(override)));
    }
    for (Path dir = start.toAbsolutePath().normalize(); dir != null; dir = dir.getParent()) {
      if (Files.isRegularFile(dir.resolve("labs").resolve("course.yaml"))) {
        return Optional.of(new ContentDirs(dir));
      }
    }
    return Optional.empty();
  }
}
