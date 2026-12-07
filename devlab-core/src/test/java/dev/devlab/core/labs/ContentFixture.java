package dev.devlab.core.labs;

import dev.devlab.core.ContentDirs;
import java.io.IOException;
import java.io.UncheckedIOException;
import java.nio.charset.StandardCharsets;
import java.nio.file.Files;
import java.nio.file.Path;

/** Writes a small, valid content tree (1 module, 1 lab, 1 VM) that tests can then break. */
public final class ContentFixture {

  public static final String LAB_ID = "1.1-hello";

  public static final String LAB_YAML =
      """
      id: 1.1-hello
      module: 1
      order: 1
      title:
        en: Say hello
        uz: Salom
      difficulty: easy
      minutes: 5
      requires: []
      profile: lite
      vms: [lab1]
      setup:
        on: lab1
        script: setup.sh
        timeoutSeconds: 60
      check:
        on: lab1
        script: check.sh
        timeoutSeconds: 30
      hints: [hints/1.md]
      links:
        - label: Open site
          vm: lab1
          port: 80
          path: /
      tags: [bash]
      """;

  private final Path root;

  private ContentFixture(Path root) {
    this.root = root;
  }

  public static ContentFixture create(Path root) {
    ContentFixture f = new ContentFixture(root);
    f.write(
        "labs/course.yaml",
        """
        formatVersion: 1
        modules:
          - id: 1
            dir: 01-foundation
            title: { en: "Foundation", uz: "Poydevor" }
        """);
    f.write("labs/01-foundation/1.1-hello/lab.yaml", LAB_YAML);
    f.write("labs/01-foundation/1.1-hello/README.md", "# Say hello\n");
    f.write("labs/01-foundation/1.1-hello/TUTORIAL.md", "## Learn\nSay hello.\n");
    f.write("labs/01-foundation/1.1-hello/setup.sh", "#!/usr/bin/env bash\necho setup\n");
    f.write("labs/01-foundation/1.1-hello/check.sh", "#!/usr/bin/env bash\necho PASS ok\n");
    f.write("labs/01-foundation/1.1-hello/hints/1.md", "Look around.\n");
    f.write("labs/01-foundation/1.1-hello/solution/solve.sh", "#!/usr/bin/env bash\ntrue\n");
    f.write(
        "vms/profiles.yaml",
        """
        standard: { cpus: 2, memory: 2G, disk: 15G }
        lite:     { cpus: 1, memory: 1G, disk: 10G }
        big:      { cpus: 4, memory: 6G, disk: 30G }
        """);
    f.write(
        "vms/lab1.yaml",
        """
        name: lab1
        image: "24.04"
        size: standard
        cloudInit: [base-cloud-init.yaml]
        """);
    f.write("vms/base-cloud-init.yaml", "package_update: true\n");
    f.write("vm-lib/check.sh", "#!/usr/bin/env bash\n");
    return f;
  }

  public ContentDirs dirs() {
    return new ContentDirs(root);
  }

  public Path labDir() {
    return root.resolve("labs/01-foundation/1.1-hello");
  }

  public ContentFixture write(String relative, String content) {
    try {
      Path p = root.resolve(relative);
      Files.createDirectories(p.getParent());
      Files.writeString(p, content, StandardCharsets.UTF_8);
      return this;
    } catch (IOException e) {
      throw new UncheckedIOException(e);
    }
  }

  public String read(String relative) {
    try {
      return Files.readString(root.resolve(relative), StandardCharsets.UTF_8);
    } catch (IOException e) {
      throw new UncheckedIOException(e);
    }
  }

  public ContentFixture labYaml(String content) {
    return write("labs/01-foundation/1.1-hello/lab.yaml", content);
  }

  public ContentFixture delete(String relative) {
    try {
      Files.delete(root.resolve(relative));
      return this;
    } catch (IOException e) {
      throw new UncheckedIOException(e);
    }
  }
}
