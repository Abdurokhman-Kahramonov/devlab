package dev.devlab.cli;

import dev.devlab.core.ContentDirs;
import dev.devlab.core.labs.LabRepository;
import dev.devlab.core.labs.LabValidator;
import dev.devlab.core.labs.LintProblem;
import dev.devlab.core.labs.Yaml;
import java.io.PrintWriter;
import java.nio.file.Files;
import java.nio.file.Path;
import java.util.List;
import java.util.concurrent.Callable;
import picocli.CommandLine.Command;
import picocli.CommandLine.Model.CommandSpec;
import picocli.CommandLine.Parameters;
import picocli.CommandLine.Spec;

/** {@code devlab lint [labs/]}: validates lab content. Works without the app running. */
@Command(
    name = "lint",
    description = "Validate lab content (labs/, vms/, vm-lib/). Exit code 1 if anything is wrong.")
class LintCommand implements Callable<Integer> {

  @Spec CommandSpec spec;

  @Parameters(
      arity = "0..1",
      paramLabel = "PATH",
      description = "The labs/ folder or the folder containing it (default: current folder).")
  Path path = Path.of(".");

  @Override
  public Integer call() {
    PrintWriter out = spec.commandLine().getOut();
    PrintWriter err = spec.commandLine().getErr();
    Path root = contentRoot(path.toAbsolutePath().normalize());
    if (!Files.isRegularFile(root.resolve("labs").resolve("course.yaml"))) {
      err.println("No labs/course.yaml found in " + root);
      return 2;
    }
    ContentDirs content = new ContentDirs(root);
    Yaml yaml = new Yaml();
    List<LintProblem> problems = new LabValidator(yaml).validate(content);
    for (LintProblem p : problems) {
      err.println("ERROR " + p.describe(root));
    }
    if (!problems.isEmpty()) {
      err.println(problems.size() + " problem(s) found.");
      return 1;
    }
    int labs = new LabRepository(content, yaml).labs().size();
    out.println("OK: " + labs + " lab(s), no problems.");
    return 0;
  }

  /** Accepts either {@code labs/} itself or its parent. */
  static Path contentRoot(Path p) {
    if (Files.isRegularFile(p.resolve("course.yaml")) && p.getParent() != null) {
      return p.getParent();
    }
    return p;
  }
}
