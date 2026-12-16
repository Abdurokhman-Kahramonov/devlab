package dev.devlab.core.engine;

import static org.assertj.core.api.Assertions.assertThat;

import dev.devlab.core.ContentDirs;
import dev.devlab.core.DevlabHome;
import dev.devlab.core.labs.ContentFixture;
import dev.devlab.core.labs.VmCatalog;
import dev.devlab.core.labs.Yaml;
import java.nio.file.Files;
import java.nio.file.Path;
import java.util.LinkedHashMap;
import java.util.List;
import java.util.Map;
import org.junit.jupiter.api.Test;
import org.junit.jupiter.api.io.TempDir;
import tools.jackson.core.type.TypeReference;

class CloudInitRendererTest {

  @TempDir Path dir;

  @Test
  @SuppressWarnings("unchecked")
  void mergesFiles_andAddsKeyHostnameAndLib() throws Exception {
    ContentFixture f = ContentFixture.create(dir.resolve("content"));
    f.write(
        "vms/base-cloud-init.yaml",
        "#cloud-config\nusers:\n  - default\n  - name: learner\n    shell: /bin/bash\n"
            + "packages: [curl]\nwrite_files:\n  - path: /etc/a\n    content: a\n");
    f.write("vms/extra.yaml", "packages: [nginx]\nruncmd: [\"echo hi\"]\n");
    f.write(
        "vms/lab1.yaml",
        "name: lab1\nimage: \"24.04\"\nsize: standard\ncloudInit: [base-cloud-init.yaml, extra.yaml]\n");
    f.write("vm-lib/check.sh", "#!/usr/bin/env bash\r\ncheck() { :; }\r\n");
    Yaml yaml = new Yaml();
    DevlabHome home = new DevlabHome(dir.resolve("home"));

    Path out =
        new CloudInitRenderer(f.dirs(), new VmCatalog(f.dirs(), yaml), yaml, home)
            .render("lab1", "ssh-ed25519 AAAA devlab");

    String text = Files.readString(out);
    assertThat(text).startsWith("#cloud-config\n");
    Map<String, Object> ci =
        yaml.mapper().readValue(text, new TypeReference<LinkedHashMap<String, Object>>() {});
    assertThat(ci.get("hostname")).isEqualTo("lab1");
    assertThat(ci.get("disable_root")).isEqualTo(false);
    assertThat((List<Object>) ci.get("packages")).containsExactly("curl", "nginx");
    assertThat((List<Object>) ci.get("ssh_authorized_keys"))
        .containsExactly("ssh-ed25519 AAAA devlab");
    List<Object> users = (List<Object>) ci.get("users");
    assertThat(users.getFirst()).isEqualTo("default");
    assertThat((Map<String, Object>) users.get(1))
        .containsEntry("ssh_authorized_keys", List.of("ssh-ed25519 AAAA devlab"));
    List<Map<String, Object>> files = (List<Map<String, Object>>) ci.get("write_files");
    assertThat(files)
        .extracting(m -> m.get("path"))
        .containsExactly("/etc/a", "/opt/devlab/lib/check.sh");
    assertThat((String) files.get(1).get("content")).doesNotContain("\r").contains("check()");
  }

  @Test
  void repositoryBaseCloudInit_renders() {
    ContentDirs content = new ContentDirs(Path.of("..").toAbsolutePath().normalize());
    Yaml yaml = new Yaml();

    Path out =
        new CloudInitRenderer(content, new VmCatalog(content, yaml), yaml, new DevlabHome(dir))
            .render("lab1", "ssh-ed25519 AAAA devlab");

    assertThat(out)
        .content()
        .contains("name: learner")
        .contains("/opt/devlab/lib/check.sh")
        .contains("manage_etc_hosts: false");
  }

  /** cloud-init makes one script of runcmd: a failed step has to end it, before the next one. */
  @Test
  void repositoryRuncmd_stopsAtFirstFailure_andInstallsBasePackagesFirst() throws Exception {
    ContentDirs content = new ContentDirs(Path.of("..").toAbsolutePath().normalize());
    Yaml yaml = new Yaml();

    Path out =
        new CloudInitRenderer(content, new VmCatalog(content, yaml), yaml, new DevlabHome(dir))
            .render("web1", "ssh-ed25519 AAAA devlab");

    Map<String, Object> ci =
        yaml.mapper()
            .readValue(
                Files.readString(out), new TypeReference<LinkedHashMap<String, Object>>() {});
    assertThat(ci).doesNotContainKeys("packages", "package_update");
    List<?> runcmd = (List<?>) ci.get("runcmd");
    assertThat(runcmd).hasSize(4);
    assertThat(runcmd.get(0)).isEqualTo("set -e");
    assertThat(runcmd.get(2).toString()).contains("devlab_apt_base");
    assertThat(runcmd.get(3).toString()).contains("devlab_apt_cache");
  }
}
