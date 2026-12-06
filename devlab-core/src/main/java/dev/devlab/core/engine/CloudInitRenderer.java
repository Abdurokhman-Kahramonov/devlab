package dev.devlab.core.engine;

import dev.devlab.core.ContentDirs;
import dev.devlab.core.DevlabHome;
import dev.devlab.core.labs.LabFormatException;
import dev.devlab.core.labs.VmCatalog;
import dev.devlab.core.labs.Yaml;
import dev.devlab.core.model.VmDefinition;
import java.io.IOException;
import java.io.UncheckedIOException;
import java.nio.charset.StandardCharsets;
import java.nio.file.Files;
import java.nio.file.Path;
import java.util.ArrayList;
import java.util.LinkedHashMap;
import java.util.List;
import java.util.Map;
import java.util.stream.Stream;
import tools.jackson.core.type.TypeReference;
import tools.jackson.dataformat.yaml.YAMLMapper;
import tools.jackson.dataformat.yaml.YAMLWriteFeature;

/**
 * Builds the cloud-init user-data for one VM: merges the files listed in {@code vms/<vm>.yaml} in
 * order (maps merged, lists appended, later scalars win), then adds what devlab needs: hostname,
 * devlab's SSH public key for root and every user, and the {@code vm-lib/} helpers at {@code
 * /opt/devlab/lib/}. Written to {@code ~/.devlab/cloud-init/<vm>.yaml}.
 */
public final class CloudInitRenderer {

  static final String LIB_DIR = "/opt/devlab/lib/";

  private final ContentDirs content;
  private final VmCatalog vms;
  private final Yaml yaml;
  private final DevlabHome home;
  private final YAMLMapper writer =
      YAMLMapper.builder()
          .disable(YAMLWriteFeature.WRITE_DOC_START_MARKER)
          .enable(YAMLWriteFeature.MINIMIZE_QUOTES)
          .enable(YAMLWriteFeature.LITERAL_BLOCK_STYLE)
          .build();

  public CloudInitRenderer(ContentDirs content, VmCatalog vms, Yaml yaml, DevlabHome home) {
    this.content = content;
    this.vms = vms;
    this.yaml = yaml;
    this.home = home;
  }

  public Path render(String vmName, String sshPublicKey) {
    VmDefinition def =
        vms.definition(vmName)
            .orElseThrow(() ->
                new LabFormatException(vms.definitionFile(vmName), "VM definition not found"));
    Map<String, Object> merged = new LinkedHashMap<>();
    for (String file : def.cloudInit()) {
      Path path = content.vms().resolve(file).normalize();
      if (!path.startsWith(content.vms())) {
        throw new LabFormatException(path, "cloud-init file must be inside vms/");
      }
      merge(merged, read(path));
    }
    addDevlabParts(merged, vmName, sshPublicKey);

    Path out = home.cloudInitDir().resolve(vmName + ".yaml");
    try {
      Files.createDirectories(out.getParent());
      Files.writeString(
          out, "#cloud-config\n" + writer.writeValueAsString(merged), StandardCharsets.UTF_8);
      return out;
    } catch (IOException e) {
      throw new UncheckedIOException("Cannot write " + out, e);
    }
  }

  private Map<String, Object> read(Path path) {
    try {
      Map<String, Object> map =
          yaml.mapper()
              .readValue(path.toFile(), new TypeReference<LinkedHashMap<String, Object>>() {});
      return map == null ? new LinkedHashMap<>() : map;
    } catch (tools.jackson.core.JacksonException e) {
      throw new LabFormatException(path, e.getOriginalMessage(), e);
    }
  }

  @SuppressWarnings("unchecked")
  static void merge(Map<String, Object> target, Map<String, Object> source) {
    for (Map.Entry<String, Object> e : source.entrySet()) {
      Object existing = target.get(e.getKey());
      Object incoming = e.getValue();
      if (existing instanceof Map<?, ?> a && incoming instanceof Map<?, ?> b) {
        Map<String, Object> copy = new LinkedHashMap<>((Map<String, Object>) a);
        merge(copy, (Map<String, Object>) b);
        target.put(e.getKey(), copy);
      } else if (existing instanceof List<?> a && incoming instanceof List<?> b) {
        List<Object> both = new ArrayList<>(a);
        both.addAll(b);
        target.put(e.getKey(), both);
      } else {
        target.put(e.getKey(), incoming);
      }
    }
  }

  @SuppressWarnings("unchecked")
  private void addDevlabParts(Map<String, Object> ci, String vmName, String key) {
    ci.put("hostname", vmName);
    ci.put("preserve_hostname", false);
    // Root (disable_root: false) and the default user get the key from the top-level list.
    ci.put("disable_root", false);
    appendTo(ci, "ssh_authorized_keys", key);
    Object users = ci.get("users");
    if (users instanceof List<?> list) {
      List<Object> updated = new ArrayList<>();
      for (Object u : list) {
        if (u instanceof Map<?, ?> m) {
          Map<String, Object> user = new LinkedHashMap<>((Map<String, Object>) m);
          appendTo(user, "ssh_authorized_keys", key);
          updated.add(user);
        } else {
          updated.add(u);
        }
      }
      ci.put("users", updated);
    }
    for (Map<String, Object> f : libFiles()) {
      appendTo(ci, "write_files", f);
    }
  }

  private List<Map<String, Object>> libFiles() {
    if (!Files.isDirectory(content.vmLib())) {
      return List.of();
    }
    try (Stream<Path> files = Files.list(content.vmLib())) {
      List<Map<String, Object>> result = new ArrayList<>();
      for (Path f : files.filter(Files::isRegularFile).sorted().toList()) {
        Map<String, Object> entry = new LinkedHashMap<>();
        entry.put("path", LIB_DIR + f.getFileName());
        entry.put("permissions", "0755");
        entry.put("content", Files.readString(f, StandardCharsets.UTF_8).replace("\r\n", "\n"));
        result.add(entry);
      }
      return result;
    } catch (IOException e) {
      throw new UncheckedIOException("Cannot read " + content.vmLib(), e);
    }
  }

  @SuppressWarnings("unchecked")
  private static void appendTo(Map<String, Object> map, String key, Object value) {
    Object existing = map.get(key);
    List<Object> list =
        existing instanceof List<?> l ? new ArrayList<>((List<Object>) l) : new ArrayList<>();
    list.add(value);
    map.put(key, list);
  }
}
