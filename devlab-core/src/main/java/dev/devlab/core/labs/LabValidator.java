package dev.devlab.core.labs;

import dev.devlab.core.ContentDirs;
import dev.devlab.core.Ids;
import dev.devlab.core.model.Lab;
import dev.devlab.core.model.LabDefinition;
import dev.devlab.core.model.LabLink;
import dev.devlab.core.model.ModuleInfo;
import dev.devlab.core.model.ScriptRef;
import dev.devlab.core.model.VmDefinition;
import dev.devlab.core.model.VmResources;
import java.io.IOException;
import java.nio.charset.StandardCharsets;
import java.nio.file.Files;
import java.nio.file.Path;
import java.util.ArrayList;
import java.util.HashMap;
import java.util.HashSet;
import java.util.List;
import java.util.Map;
import java.util.Set;
import java.util.stream.Stream;

/**
 * Checks lab content against the format contract (project.md 6.2 and 7). Used by {@code devlab
 * lint}, CI, and the app at startup. Validates data only: nothing is executed.
 */
public final class LabValidator {

  static final String SHEBANG = "#!/usr/bin/env bash";

  private final Yaml yaml;

  public LabValidator(Yaml yaml) {
    this.yaml = yaml;
  }

  public List<LintProblem> validate(ContentDirs content) {
    List<LintProblem> problems = new ArrayList<>();
    VmCatalog vms = new VmCatalog(content, yaml);
    Set<String> profileNames = validateVms(content, vms, problems);

    LabRepository repo = new LabRepository(content, yaml);
    problems.addAll(repo.problems());

    Map<String, Integer> moduleIds = new HashMap<>();
    Set<Integer> seenModuleIds = new HashSet<>();
    for (ModuleInfo m : repo.course().modules()) {
      Path courseFile = content.labs().resolve("course.yaml");
      if (!seenModuleIds.add(m.id())) {
        problems.add(new LintProblem(courseFile, "duplicate module id " + m.id()));
      }
      if (m.title() == null || !m.title().hasEnglish()) {
        problems.add(new LintProblem(courseFile, "module " + m.id() + ": title.en is required"));
      }
      moduleIds.put(m.dir(), m.id());
    }

    Set<String> labIds = new HashSet<>();
    for (Lab lab : repo.labs()) {
      if (!labIds.add(lab.id())) {
        problems.add(
            new LintProblem(lab.dir().resolve("lab.yaml"), "duplicate lab id " + lab.id()));
      }
    }
    for (Lab lab : repo.labs()) {
      validateLab(lab, content, vms, profileNames, moduleIds, labIds, problems);
    }
    return problems;
  }

  private Set<String> validateVms(ContentDirs content, VmCatalog vms, List<LintProblem> problems) {
    Set<String> profileNames = new HashSet<>();
    try {
      Map<String, VmResources> profiles = vms.profiles();
      profileNames.addAll(profiles.keySet());
      for (String required : List.of("standard", "lite")) {
        if (!profiles.containsKey(required)) {
          problems.add(
              new LintProblem(vms.profilesFile(), "profile '" + required + "' is required"));
        }
      }
    } catch (LabFormatException e) {
      problems.add(
          new LintProblem(vms.profilesFile(), LabRepository.stripFile(e, vms.profilesFile())));
    }
    if (!Files.isDirectory(content.vms())) {
      return profileNames;
    }
    try (Stream<Path> files = Files.list(content.vms())) {
      for (Path file : files.sorted().toList()) {
        String fileName = file.getFileName().toString();
        if (!fileName.endsWith(".yaml")
            || fileName.equals("profiles.yaml")
            || fileName.contains("cloud-init")) {
          continue;
        }
        String vmName = fileName.substring(0, fileName.length() - ".yaml".length());
        if (!Ids.isVmName(vmName)) {
          problems.add(new LintProblem(file, "VM file name must match " + Ids.VM_NAME.pattern()));
          continue;
        }
        try {
          VmDefinition def = yaml.read(file, VmDefinition.class);
          if (!vmName.equals(def.name())) {
            problems.add(
                new LintProblem(file, "name '" + def.name() + "' must match the file name"));
          }
          if (def.image() == null || def.image().isBlank()) {
            problems.add(new LintProblem(file, "image is required"));
          }
          if (def.size() != null
              && def.size().isProfile()
              && !profileNames.isEmpty()
              && !profileNames.contains(def.size().profile())) {
            problems.add(new LintProblem(file, "unknown size profile: " + def.size().profile()));
          }
          if (def.cloudInit().isEmpty()) {
            problems.add(new LintProblem(file, "cloudInit must list at least one file"));
          }
          for (String ci : def.cloudInit()) {
            requireFileInside(content.vms(), ci, file, "cloudInit file", problems);
          }
        } catch (LabFormatException e) {
          problems.add(new LintProblem(file, LabRepository.stripFile(e, file)));
        }
      }
    } catch (IOException e) {
      problems.add(new LintProblem(content.vms(), "cannot list folder: " + e.getMessage()));
    }
    return profileNames;
  }

  private void validateLab(
      Lab lab,
      ContentDirs content,
      VmCatalog vms,
      Set<String> profileNames,
      Map<String, Integer> moduleIds,
      Set<String> labIds,
      List<LintProblem> problems) {
    LabDefinition d = lab.definition();
    Path file = lab.dir().resolve("lab.yaml");
    String folder = lab.dir().getFileName().toString();

    if (d.id() == null || !Ids.isLabId(d.id())) {
      problems.add(new LintProblem(file, "id must match " + Ids.LAB_ID.pattern()));
    } else if (!d.id().equals(folder)) {
      problems.add(
          new LintProblem(file, "id '" + d.id() + "' must match folder name '" + folder + "'"));
    }
    Integer moduleId = moduleIds.get(lab.dir().getParent().getFileName().toString());
    if (moduleId != null && moduleId != d.module()) {
      problems.add(
          new LintProblem(
              file, "module is " + d.module() + " but the lab is in module " + moduleId));
    }
    if (d.id() != null
        && Ids.isLabId(d.id())
        && !d.id().startsWith(d.module() + "." + d.order() + "-")) {
      problems.add(
          new LintProblem(
              file,
              "id must start with '<module>.<order>-' (" + d.module() + "." + d.order() + "-)"));
    }
    if (d.title() == null || !d.title().hasEnglish()) {
      problems.add(new LintProblem(file, "title.en is required"));
    }
    if (d.difficulty() == null) {
      problems.add(new LintProblem(file, "difficulty is required (easy | medium | hard | boss)"));
    }
    if (d.minutes() <= 0) {
      problems.add(new LintProblem(file, "minutes must be > 0"));
    }
    if (d.profile() != null && !profileNames.isEmpty() && !profileNames.contains(d.profile())) {
      problems.add(new LintProblem(file, "unknown profile: " + d.profile()));
    }
    for (String req : d.requires()) {
      if (!labIds.contains(req)) {
        problems.add(new LintProblem(file, "requires unknown lab: " + req));
      }
    }
    if (d.vms().isEmpty()) {
      problems.add(new LintProblem(file, "vms must list at least one VM"));
    }
    for (String vm : d.vms()) {
      if (!vms.exists(vm)) {
        problems.add(new LintProblem(file, "VM '" + vm + "' has no definition in vms/"));
      }
    }
    validateScripts("setup", d.setup(), d, lab, problems);
    validateScripts("check", d.check(), d, lab, problems);
    for (String hint : d.hints()) {
      requireFileInside(lab.dir(), hint, file, "hint", problems);
    }
    for (LabLink link : d.links()) {
      if (link.label() == null || link.label().isBlank()) {
        problems.add(new LintProblem(file, "link label is required"));
      }
      if (!d.vms().contains(link.vm())) {
        problems.add(new LintProblem(file, "link VM '" + link.vm() + "' must be one of vms"));
      }
      if (link.port() < 1 || link.port() > 65535) {
        problems.add(new LintProblem(file, "link port must be 1-65535"));
      }
      if (link.path() != null && !link.path().startsWith("/")) {
        problems.add(new LintProblem(file, "link path must start with /"));
      }
    }
    requireFileInside(lab.dir(), "README.md", file, "README", problems);
    requireFileInside(lab.dir(), "TUTORIAL.md", file, "tutorial", problems);
    validateTutorials(lab.dir(), problems);
    requireFileInside(lab.dir(), "solution/solve.sh", file, "solution", problems);
    validateSolveScriptNames(lab.dir(), d, file, problems);
    validateAllScripts(lab.dir(), problems);
  }

  /**
   * Parses {@code TUTORIAL.md} and its translation if present (project.md 6.7); presence is checked
   * in validateLab.
   */
  private static void validateTutorials(Path labDir, List<LintProblem> problems) {
    for (String name : List.of("TUTORIAL.md", "TUTORIAL.uz.md")) {
      Path tutorial = labDir.resolve(name);
      if (!Files.isRegularFile(tutorial)) {
        continue;
      }
      try {
        for (String problem : Tutorial.problems(Files.readString(tutorial))) {
          problems.add(new LintProblem(tutorial, problem));
        }
      } catch (IOException e) {
        problems.add(new LintProblem(tutorial, "cannot read: " + e.getMessage()));
      }
    }
  }

  /** One script or a list (D14); scripts land in one folder per VM, so names must differ there. */
  private void validateScripts(
      String key, List<ScriptRef> refs, LabDefinition d, Lab lab, List<LintProblem> problems) {
    Path file = lab.dir().resolve("lab.yaml");
    if (refs.isEmpty()) {
      problems.add(new LintProblem(file, key + " is required"));
      return;
    }
    Set<String> seen = new HashSet<>();
    for (ScriptRef ref : refs) {
      validateScript(key, ref, d, lab, problems);
      if (ref.script() != null) {
        String name = Path.of(ref.script()).getFileName().toString();
        if (!seen.add(ref.on() + "/" + name)) {
          problems.add(
              new LintProblem(
                  file, key + ": two scripts named '" + name + "' would run on " + ref.on()));
        }
      }
    }
  }

  /**
   * {@code solution/solve-<vm>.sh} must name one of the lab's VMs (LabCycleVmTest runs it there).
   */
  private static void validateSolveScriptNames(
      Path labDir, LabDefinition d, Path file, List<LintProblem> problems) {
    Path solution = labDir.resolve("solution");
    if (!Files.isDirectory(solution)) {
      return;
    }
    try (Stream<Path> files = Files.list(solution)) {
      for (Path f : files.sorted().toList()) {
        String name = f.getFileName().toString();
        if (name.startsWith("solve-") && name.endsWith(".sh")) {
          String vm = name.substring("solve-".length(), name.length() - ".sh".length());
          if (!d.vms().contains(vm)) {
            problems.add(
                new LintProblem(
                    f, "solve-<vm>.sh must name one of vms " + d.vms() + ", not " + vm));
          }
        }
      }
    } catch (IOException e) {
      problems.add(new LintProblem(file, "cannot read solution folder: " + e.getMessage()));
    }
  }

  private void validateScript(
      String key, ScriptRef ref, LabDefinition d, Lab lab, List<LintProblem> problems) {
    Path file = lab.dir().resolve("lab.yaml");
    if (ref.on() == null || !d.vms().contains(ref.on())) {
      problems.add(new LintProblem(file, key + ".on must be one of vms " + d.vms()));
    }
    if (ref.timeoutSeconds() <= 0) {
      problems.add(new LintProblem(file, key + ".timeoutSeconds must be > 0"));
    }
    requireFileInside(lab.dir(), ref.script(), file, key + ".script", problems);
  }

  /** Every *.sh in the lab: bash shebang, LF only. */
  private void validateAllScripts(Path labDir, List<LintProblem> problems) {
    try (Stream<Path> files = Files.walk(labDir)) {
      for (Path script : files.filter(p -> p.toString().endsWith(".sh")).sorted().toList()) {
        String text = Files.readString(script, StandardCharsets.UTF_8);
        if (!text.startsWith(SHEBANG + "\n") && !text.equals(SHEBANG)) {
          problems.add(new LintProblem(script, "must start with '" + SHEBANG + "'"));
        }
        if (text.indexOf('\r') >= 0) {
          problems.add(new LintProblem(script, "has CRLF line endings; use LF"));
        }
      }
    } catch (IOException e) {
      problems.add(new LintProblem(labDir, "cannot read scripts: " + e.getMessage()));
    }
  }

  /** The referenced file exists and stays inside {@code base} (no {@code ../} escapes). */
  static void requireFileInside(
      Path base, String relative, Path referencedFrom, String what, List<LintProblem> problems) {
    if (relative == null || relative.isBlank()) {
      problems.add(new LintProblem(referencedFrom, what + " path is empty"));
      return;
    }
    Path resolved;
    try {
      resolved = base.resolve(relative).normalize();
    } catch (java.nio.file.InvalidPathException e) {
      problems.add(new LintProblem(referencedFrom, what + " path is invalid: " + relative));
      return;
    }
    if (!resolved.startsWith(base.normalize()) || Path.of(relative).isAbsolute()) {
      problems.add(
          new LintProblem(
              referencedFrom, what + " must stay inside " + base.getFileName() + ": " + relative));
    } else if (!Files.isRegularFile(resolved)) {
      problems.add(new LintProblem(referencedFrom, what + " not found: " + relative));
    }
  }
}
