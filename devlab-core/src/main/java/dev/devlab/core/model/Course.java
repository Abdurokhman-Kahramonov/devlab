package dev.devlab.core.model;

import java.time.Instant;
import java.util.List;

/**
 * The course as the UI shows it: modules in order, each with its labs and the learner's progress.
 */
public record Course(List<CourseModule> modules) {

  public record CourseModule(ModuleInfo info, List<LabSummary> labs) {}

  public record LabSummary(
      String id,
      LocalizedText title,
      Difficulty difficulty,
      int minutes,
      List<String> requires,
      LabStatus status,
      Instant startedAt) {}
}
