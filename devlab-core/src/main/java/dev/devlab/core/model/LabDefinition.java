package dev.devlab.core.model;

import com.fasterxml.jackson.annotation.JsonFormat;
import java.util.List;

/**
 * The contents of {@code lab.yaml} (project.md 6.2), exactly as written by the lab author. {@code
 * setup} and {@code check} may be one script or a list of scripts on several VMs (decision D14).
 */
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
    @JsonFormat(with = JsonFormat.Feature.ACCEPT_SINGLE_VALUE_AS_ARRAY) List<ScriptRef> setup,
    @JsonFormat(with = JsonFormat.Feature.ACCEPT_SINGLE_VALUE_AS_ARRAY) List<ScriptRef> check,
    List<String> hints,
    List<LabLink> links,
    List<String> tags) {

  public LabDefinition {
    requires = requires == null ? List.of() : List.copyOf(requires);
    vms = vms == null ? List.of() : List.copyOf(vms);
    setup = setup == null ? List.of() : setup.stream().filter(java.util.Objects::nonNull).toList();
    check = check == null ? List.of() : check.stream().filter(java.util.Objects::nonNull).toList();
    hints = hints == null ? List.of() : List.copyOf(hints);
    links = links == null ? List.of() : List.copyOf(links);
    tags = tags == null ? List.of() : List.copyOf(tags);
  }
}
