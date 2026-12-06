package dev.devlab.core.model;

import java.nio.file.Path;

/** A loaded lab: its definition plus the folder it came from. */
public record Lab(LabDefinition definition, Path dir) {

  public String id() {
    return definition.id();
  }
}
