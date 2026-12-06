package dev.devlab.cli;

import static org.assertj.core.api.Assertions.assertThat;
import static org.assertj.core.api.Assertions.assertThatThrownBy;

import dev.devlab.core.DevlabHome;
import java.io.PrintWriter;
import java.io.StringWriter;
import java.nio.file.Path;
import org.junit.jupiter.api.Test;
import org.junit.jupiter.api.io.TempDir;

class AppLauncherTest {

  @TempDir Path dir;

  PrintWriter err = new PrintWriter(new StringWriter());

  @Test
  void notRunning_andNoInstallFolder_saysHowToStartIt() {
    AppLauncher launcher = new AppLauncher(new DevlabHome(dir.resolve("home")), null);

    assertThat(launcher.running()).isEmpty();
    assertThatThrownBy(() -> launcher.ensureRunning(false, err))
        .isInstanceOf(CliException.class)
        .hasMessageContaining("devlab is not running");
  }

  @Test
  void brokenInstall_missingAppJar_isReported() {
    AppLauncher launcher =
        new AppLauncher(new DevlabHome(dir.resolve("home")), dir.resolve("app").toString());

    assertThatThrownBy(() -> launcher.ensureRunning(false, err))
        .isInstanceOf(CliException.class)
        .hasMessageContaining("devlab-app.jar is missing");
  }

  @Test
  void javaExecutable_isFromOwnRuntime() {
    Path java = AppLauncher.javaExecutable();

    assertThat(java).startsWith(Path.of(System.getProperty("java.home")));
    assertThat(java.getFileName().toString()).isIn("java", "javaw.exe");
  }
}
