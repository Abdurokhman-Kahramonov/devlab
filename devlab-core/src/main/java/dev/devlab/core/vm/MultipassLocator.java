package dev.devlab.core.vm;

import java.io.File;
import java.nio.file.Files;
import java.nio.file.Path;
import java.util.ArrayList;
import java.util.List;
import java.util.Locale;
import java.util.Optional;
import java.util.function.Predicate;

/** Finds the {@code multipass} binary: PATH first, then the standard install locations. */
public final class MultipassLocator {

  private final String osName;
  private final String pathEnv;
  private final Predicate<Path> isExecutable;

  public MultipassLocator() {
    this(
        System.getProperty("os.name"),
        System.getenv("PATH"),
        p -> Files.isRegularFile(p) && Files.isExecutable(p));
  }

  MultipassLocator(String osName, String pathEnv, Predicate<Path> isExecutable) {
    this.osName = osName == null ? "" : osName.toLowerCase(Locale.ROOT);
    this.pathEnv = pathEnv == null ? "" : pathEnv;
    this.isExecutable = isExecutable;
  }

  public Optional<Path> find() {
    return candidates().stream().filter(isExecutable).findFirst();
  }

  List<Path> candidates() {
    boolean windows = osName.contains("win");
    String exe = windows ? "multipass.exe" : "multipass";
    List<Path> result = new ArrayList<>();
    for (String dir : pathEnv.split(File.pathSeparator)) {
      if (!dir.isBlank()) {
        try {
          result.add(Path.of(dir.trim().replace("\"", "")).resolve(exe));
        } catch (java.nio.file.InvalidPathException ignored) {
          // A malformed PATH entry is not our problem; skip it.
        }
      }
    }
    if (windows) {
      result.add(Path.of("C:\\Program Files\\Multipass\\bin\\multipass.exe"));
    } else {
      result.add(Path.of("/usr/local/bin/multipass"));
      result.add(Path.of("/snap/bin/multipass"));
      result.add(Path.of("/opt/homebrew/bin/multipass"));
    }
    return result;
  }
}
