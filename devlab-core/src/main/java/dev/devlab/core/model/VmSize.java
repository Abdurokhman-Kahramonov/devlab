package dev.devlab.core.model;

import com.fasterxml.jackson.annotation.JsonCreator;
import com.fasterxml.jackson.annotation.JsonProperty;

/**
 * {@code size:} in a VM file: either a profile name ({@code standard}) or explicit resources
 * ({@code {cpus: 4, memory: 6G, disk: 30G}}).
 */
public record VmSize(String profile, VmResources resources) {

  @JsonCreator(mode = JsonCreator.Mode.DELEGATING)
  public static VmSize ofProfile(String profile) {
    return new VmSize(profile, null);
  }

  @JsonCreator(mode = JsonCreator.Mode.PROPERTIES)
  public static VmSize ofResources(
      @JsonProperty("cpus") int cpus,
      @JsonProperty("memory") String memory,
      @JsonProperty("disk") String disk) {
    return new VmSize(null, new VmResources(cpus, memory, disk));
  }

  public boolean isProfile() {
    return profile != null;
  }
}
