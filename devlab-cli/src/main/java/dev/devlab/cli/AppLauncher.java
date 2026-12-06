package dev.devlab.cli;

import dev.devlab.core.DevlabHome;
import dev.devlab.core.instance.RunningInstance;
import dev.devlab.core.instance.RunningInstance.Instance;
import java.io.File;
import java.io.IOException;
import java.nio.file.Files;
import java.nio.file.Path;
import java.time.Duration;
import java.time.Instant;
import java.util.List;
import java.util.Locale;
import java.util.Optional;

/**
 * Finds the running devlab, or starts it (D15). The app runs as its own background process from the
 * Java runtime the CLI itself runs on, with the jar and content from the install folder that the
 * launcher passes as {@code devlab.app-dir}. This is the only process the CLI starts; VM and SSH
 * work stays behind {@code VmProvider}/{@code RemoteExec} inside the app (rule 6).
 */
class AppLauncher {

  static final String APP_DIR_PROPERTY = "devlab.app-dir";
  static final String APP_JAR = "devlab-app.jar";
  static final Duration START_TIMEOUT = Duration.ofSeconds(90);

  private final DevlabHome home;
  private final String appDir;

  AppLauncher(DevlabHome home, String appDir) {
    this.home = home;
    this.appDir = appDir;
  }

  static AppLauncher fromEnvironment() {
    return new AppLauncher(DevlabHome.resolveDefault(), System.getProperty(APP_DIR_PROPERTY));
  }

  Optional<Instance> running() {
    return RunningInstance.find(home.sessionFile());
  }

  /**
   * The running instance; starts one if there is none. The app never opens the browser itself here:
   * the login URL must reach only this terminal, not the app's console log (project.md 9.4).
   */
  Instance ensureRunning(java.io.PrintWriter err) {
    Optional<Instance> found = running();
    if (found.isPresent()) {
      return found.get();
    }
    if (appDir == null || appDir.isBlank()) {
      throw new CliException(
          "devlab is not running. Start the devlab app first"
              + " (from source: ./mvnw -pl devlab-app spring-boot:run).");
    }
    Path dir = Path.of(appDir);
    Path jar = dir.resolve(APP_JAR);
    if (!Files.isRegularFile(jar)) {
      throw new CliException("The devlab install looks broken: " + jar + " is missing.");
    }
    err.println("Starting devlab...");
    Path log = home.logsDir().resolve("app-console.log");
    home.ensureDirs();
    Process process = start(dir, jar, home, log);
    Instant until = Instant.now().plus(START_TIMEOUT);
    while (Instant.now().isBefore(until)) {
      Optional<Instance> up = running();
      if (up.isPresent()) {
        return up.get();
      }
      if (!process.isAlive()) {
        throw new CliException("devlab could not start. Details are in " + log);
      }
      sleep(Duration.ofMillis(300));
    }
    throw new CliException(
        "devlab did not start within " + START_TIMEOUT.toSeconds() + " s. Details are in " + log);
  }

  private static Process start(Path dir, Path jar, DevlabHome home, Path log) {
    // The app must use the same data folder: that is where the CLI waits for session.json.
    List<String> command =
        List.of(
            javaExecutable().toString(),
            "-D" + DevlabHome.PROPERTY + "=" + home.root(),
            "-Ddevlab.content-dir=" + dir.resolve("content"),
            "-jar",
            jar.toString(),
            "--devlab.open-browser=false");
    try {
      Files.createDirectories(log.getParent());
      if (!Files.exists(log)) {
        Files.createFile(log);
      }
      DevlabHome.restrictToOwner(log);
      return new ProcessBuilder(command)
          .directory(dir.toFile())
          .redirectInput(ProcessBuilder.Redirect.from(nullFile()))
          .redirectErrorStream(true)
          .redirectOutput(ProcessBuilder.Redirect.appendTo(log.toFile()))
          .start();
    } catch (IOException e) {
      throw new CliException("devlab could not start: " + e.getMessage());
    }
  }

  /**
   * {@code javaw} on Windows: a GUI-subsystem process doesn't attach to the console, so closing the
   * terminal that ran {@code devlab} doesn't stop the app.
   */
  static Path javaExecutable() {
    boolean windows = System.getProperty("os.name", "").toLowerCase(Locale.ROOT).startsWith("win");
    return Path.of(System.getProperty("java.home"), "bin", windows ? "javaw.exe" : "java");
  }

  private static File nullFile() {
    boolean windows = File.separatorChar == '\\';
    return new File(windows ? "NUL" : "/dev/null");
  }

  private static void sleep(Duration d) {
    try {
      Thread.sleep(d);
    } catch (InterruptedException e) {
      Thread.currentThread().interrupt();
      throw new CliException("Interrupted.");
    }
  }
}
