package dev.devlab.core;

import java.util.Arrays;
import java.util.List;
import java.util.Set;
import java.util.stream.Collectors;

/**
 * Which labs {@link LabCycleVmTest} runs: {@code -Ddevlab.it.lab=1.1-a,2.3-b} (a comma list of lab
 * ids) and/or {@code -Ddevlab.it.module=2} (lab ids starting with "2."). Both empty = every lab. CI
 * runs one job per module (decision D23).
 */
final class LabSelection {

  private LabSelection() {}

  static List<String> select(List<String> ids, String labs, String module) {
    Set<String> chosen =
        Arrays.stream(labs == null ? new String[0] : labs.split(","))
            .map(String::strip)
            .filter(s -> !s.isEmpty())
            .collect(Collectors.toSet());
    String prefix = module == null || module.isBlank() ? "" : module.strip() + ".";
    return ids.stream()
        .filter(id -> chosen.isEmpty() || chosen.contains(id))
        .filter(id -> id.startsWith(prefix))
        .toList();
  }
}
