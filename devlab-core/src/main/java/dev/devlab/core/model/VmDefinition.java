package dev.devlab.core.model;

import java.util.List;

/** The contents of {@code vms/<name>.yaml} (project.md 7.2). */
public record VmDefinition(String name, String image, VmSize size, List<String> cloudInit) {

  public VmDefinition {
    cloudInit = cloudInit == null ? List.of() : List.copyOf(cloudInit);
  }
}
