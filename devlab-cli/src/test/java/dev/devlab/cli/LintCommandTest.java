package dev.devlab.cli;

import static org.assertj.core.api.Assertions.assertThat;

import java.io.IOException;
import java.io.PrintWriter;
import java.io.StringWriter;
import java.nio.file.Files;
import java.nio.file.Path;
import org.junit.jupiter.api.Test;
import org.junit.jupiter.api.io.TempDir;
import picocli.CommandLine;

class LintCommandTest {

  @TempDir Path dir;
  final StringWriter out = new StringWriter();
  final StringWriter err = new StringWriter();

  private int run(String... args) {
    CommandLine cmd = new CommandLine(new DevlabCli());
    cmd.setOut(new PrintWriter(out));
    cmd.setErr(new PrintWriter(err));
    return cmd.execute(args);
  }

  private void write(String rel, String content) throws IOException {
    Path p = dir.resolve(rel);
    Files.createDirectories(p.getParent());
    Files.writeString(p, content);
  }

  @Test
  void noContent_exits2() {
    assertThat(run("lint", dir.toString())).isEqualTo(2);
    assertThat(err.toString()).contains("No labs/course.yaml");
  }

  @Test
  void emptyCourse_withValidVms_isOk_viaLabsFolder() throws IOException {
    write("labs/course.yaml", "formatVersion: 1\nmodules: []\n");
    write(
        "vms/profiles.yaml",
        "standard: { cpus: 2, memory: 2G, disk: 15G }\nlite: { cpus: 1, memory: 1G, disk: 10G }\n");

    assertThat(run("lint", dir.resolve("labs").toString())).isZero();
    assertThat(out.toString()).contains("OK: 0 lab(s)");
  }

  @Test
  void problems_exit1_withRelativePaths() throws IOException {
    write(
        "labs/course.yaml",
        "formatVersion: 1\nmodules:\n  - id: 1\n    dir: 01-x\n    title: { en: X }\n");
    write(
        "vms/profiles.yaml",
        "standard: { cpus: 2, memory: 2G, disk: 15G }\nlite: { cpus: 1, memory: 1G, disk: 10G }\n");

    assertThat(run("lint", dir.toString())).isEqualTo(1);
    assertThat(err.toString()).contains("ERROR labs/course.yaml: module folder not found: 01-x");
  }
}
