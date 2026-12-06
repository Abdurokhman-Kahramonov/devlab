package dev.devlab.core.model;

import java.util.List;

/** The contents of {@code labs/course.yaml}. */
public record CourseDefinition(int formatVersion, List<ModuleInfo> modules) {

  public static final int SUPPORTED_FORMAT = 1;

  public CourseDefinition {
    modules = modules == null ? List.of() : List.copyOf(modules);
  }
}
