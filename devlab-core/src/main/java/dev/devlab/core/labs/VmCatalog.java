package dev.devlab.core.labs;

import dev.devlab.core.ContentDirs;
import dev.devlab.core.Ids;
import dev.devlab.core.model.VmDefinition;
import dev.devlab.core.model.VmResources;
import dev.devlab.core.model.VmSize;
import dev.devlab.core.model.VmSpec;
import java.nio.file.Files;
import java.nio.file.Path;
import java.util.Map;
import java.util.Optional;
import tools.jackson.core.type.TypeReference;

/**
 * VM definitions from {@code vms/}: size profiles ({@code profiles.yaml}) and one file per VM
 * ({@code vms/<name>.yaml}).
 */
public final class VmCatalog {

  /** The profile that the learner's setting (standard or lite) replaces. */
  public static final String USER_SIZED_PROFILE = "standard";

  private final ContentDirs content;
  private final Yaml yaml;

  public VmCatalog(ContentDirs content, Yaml yaml) {
    this.content = content;
    this.yaml = yaml;
  }

  public Path profilesFile() {
    return content.vms().resolve("profiles.yaml");
  }

  public Map<String, VmResources> profiles() {
    Path file = profilesFile();
    if (!Files.isRegularFile(file)) {
      throw new LabFormatException(file, "file not found");
    }
    try {
      Map<String, VmResources> map =
          yaml.mapper().readValue(file.toFile(), new TypeReference<Map<String, VmResources>>() {});
      return map == null ? Map.of() : Map.copyOf(map);
    } catch (tools.jackson.core.JacksonException e) {
      throw new LabFormatException(file, Yaml.describe(e), e);
    }
  }

  public Path definitionFile(String vmName) {
    return content.vms().resolve(Ids.requireVmName(vmName) + ".yaml");
  }

  public boolean exists(String vmName) {
    return Ids.isVmName(vmName) && Files.isRegularFile(definitionFile(vmName));
  }

  public Optional<VmDefinition> definition(String vmName) {
    if (!exists(vmName)) {
      return Optional.empty();
    }
    return Optional.of(yaml.read(definitionFile(vmName), VmDefinition.class));
  }

  /**
   * Resolves a VM's size. VMs sized {@code standard} follow the learner's chosen profile ({@code
   * standard} or {@code lite}); other profiles ({@code big}) and explicit sizes are fixed.
   */
  public VmSpec spec(String vmName, String userProfile) {
    VmDefinition def =
        definition(vmName)
            .orElseThrow(
                () -> new LabFormatException(definitionFile(vmName), "VM definition not found"));
    VmSize size = def.size();
    VmResources resources;
    if (size == null) {
      resources = profile(userProfile);
    } else if (size.isProfile()) {
      String name = USER_SIZED_PROFILE.equals(size.profile()) ? userProfile : size.profile();
      resources = profile(name);
    } else {
      resources = size.resources();
    }
    return new VmSpec(def.name(), def.image(), resources);
  }

  private VmResources profile(String name) {
    VmResources r = profiles().get(name);
    if (r == null) {
      throw new LabFormatException(profilesFile(), "unknown profile: " + name);
    }
    return r;
  }
}
