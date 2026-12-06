package dev.devlab.core.labs;

import java.nio.file.Path;

/** One thing wrong with lab content, reported by {@link LabValidator}. */
public record LintProblem(Path file, String message) {

  public String describe(Path base) {
    Path shown = file.startsWith(base) ? base.relativize(file) : file;
    return shown.toString().replace('\\', '/') + ": " + message;
  }
}
