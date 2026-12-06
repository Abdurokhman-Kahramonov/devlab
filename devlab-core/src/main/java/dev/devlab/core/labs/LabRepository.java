package dev.devlab.core.labs;

import dev.devlab.core.ContentDirs;
import dev.devlab.core.Ids;
import dev.devlab.core.model.CourseDefinition;
import dev.devlab.core.model.Lab;
import dev.devlab.core.model.LabDefinition;
import dev.devlab.core.model.ModuleInfo;
import java.io.IOException;
import java.io.UncheckedIOException;
import java.nio.file.Files;
import java.nio.file.Path;
import java.util.ArrayList;
import java.util.Comparator;
import java.util.List;
import java.util.Optional;
import java.util.stream.Stream;

/**
 * Loads {@code labs/course.yaml} and every {@code labs/<module>/<lab>/lab.yaml}. Content is read
 * once; call {@link #reload()} after editing lab files. Labs that fail to load are left out and
 * reported in {@link #problems()}, so one broken lab doesn't hide the whole course.
 */
public final class LabRepository {

  private final ContentDirs content;
  private final Yaml yaml;
  private volatile Snapshot snapshot;

  private record Snapshot(CourseDefinition course, List<Lab> labs, List<LintProblem> problems) {}

  public LabRepository(ContentDirs content, Yaml yaml) {
    this.content = content;
    this.yaml = yaml;
    reload();
  }

  public synchronized void reload() {
    snapshot = load();
  }

  public CourseDefinition course() {
    return snapshot.course();
  }

  /** All loadable labs, ordered by module then {@code order}. */
  public List<Lab> labs() {
    return snapshot.labs();
  }

  public List<LintProblem> problems() {
    return snapshot.problems();
  }

  public ContentDirs content() {
    return content;
  }

  public Optional<Lab> find(String labId) {
    if (!Ids.isLabId(labId)) {
      return Optional.empty();
    }
    return labs().stream().filter(l -> l.id().equals(labId)).findFirst();
  }

  /**
   * Finds a lab by full id ({@code 1.4-processes}) or by its number ({@code 1.4}), the short form
   * the CLI accepts.
   */
  public Optional<Lab> resolve(String idOrNumber) {
    if (idOrNumber == null) {
      return Optional.empty();
    }
    Optional<Lab> exact = find(idOrNumber);
    if (exact.isPresent() || !idOrNumber.matches("^\\d+\\.\\d+$")) {
      return exact;
    }
    List<Lab> matches = labs().stream().filter(l -> l.id().startsWith(idOrNumber + "-")).toList();
    return matches.size() == 1 ? Optional.of(matches.getFirst()) : Optional.empty();
  }

  private Snapshot load() {
    List<LintProblem> problems = new ArrayList<>();
    Path courseFile = content.labs().resolve("course.yaml");
    CourseDefinition course;
    try {
      course = yaml.read(courseFile, CourseDefinition.class);
    } catch (LabFormatException e) {
      problems.add(new LintProblem(courseFile, stripFile(e, courseFile)));
      return new Snapshot(
          new CourseDefinition(CourseDefinition.SUPPORTED_FORMAT, List.of()), List.of(), problems);
    }
    if (course.formatVersion() != CourseDefinition.SUPPORTED_FORMAT) {
      problems.add(
          new LintProblem(
              courseFile,
              "formatVersion "
                  + course.formatVersion()
                  + " is not supported by this devlab version (expected "
                  + CourseDefinition.SUPPORTED_FORMAT
                  + "). Update devlab."));
      return new Snapshot(course, List.of(), problems);
    }

    List<Lab> labs = new ArrayList<>();
    for (ModuleInfo module : course.modules()) {
      Path moduleDir = content.labs().resolve(module.dir()).normalize();
      if (!moduleDir.startsWith(content.labs()) || !Files.isDirectory(moduleDir)) {
        problems.add(new LintProblem(courseFile, "module folder not found: " + module.dir()));
        continue;
      }
      for (Path labDir : labDirs(moduleDir)) {
        Path labFile = labDir.resolve("lab.yaml");
        try {
          LabDefinition def = yaml.read(labFile, LabDefinition.class);
          labs.add(new Lab(def, labDir));
        } catch (LabFormatException e) {
          problems.add(new LintProblem(labFile, stripFile(e, labFile)));
        }
      }
    }
    labs.sort(
        Comparator.comparingInt((Lab l) -> l.definition().module())
            .thenComparingInt(l -> l.definition().order())
            .thenComparing(Lab::id));
    return new Snapshot(course, List.copyOf(labs), List.copyOf(problems));
  }

  private static List<Path> labDirs(Path moduleDir) {
    try (Stream<Path> children = Files.list(moduleDir)) {
      return children
          .filter(Files::isDirectory)
          .filter(d -> Files.isRegularFile(d.resolve("lab.yaml")))
          .sorted()
          .toList();
    } catch (IOException e) {
      throw new UncheckedIOException("Cannot list " + moduleDir, e);
    }
  }

  static String stripFile(LabFormatException e, Path file) {
    String prefix = file + ": ";
    String msg = e.getMessage();
    return msg.startsWith(prefix) ? msg.substring(prefix.length()) : msg;
  }
}
