package dev.devlab.core.model;

import java.util.List;

/** The contents of {@code lab.yaml} (project.md 6.2), exactly as written by the lab author. */
public record LabDefinition(
    String id,
    int module,
    int order,
    LocalizedText title,
    Difficulty difficulty,
    int minutes,
    List<String> requires,
    String profile,
    List<String> vms,
    ScriptRef setup,
    ScriptRef check,
    List<String> hints,
    List<LabLink> links,
    List<String> tags) {

  public LabDefinition {
    requires = requires == null ? List.of() : List.copyOf(requires);
    vms = vms == null ? List.of() : List.copyOf(vms);
    hints = hints == null ? List.of() : List.copyOf(hints);
    links = links == null ? List.of() : List.copyOf(links);
    tags = tags == null ? List.of() : List.copyOf(tags);
  }
}
