package dev.devlab.core.vm;

import dev.devlab.core.Ids;
import dev.devlab.core.engine.LogSink;
import dev.devlab.core.model.VmSpec;
import dev.devlab.core.model.VmState;
import dev.devlab.core.model.VmStatus;
import java.io.IOException;
import java.io.UncheckedIOException;
import java.nio.file.Files;
import java.nio.file.Path;
import java.time.Duration;
import java.util.ArrayList;
import java.util.List;
import java.util.Locale;
import java.util.Optional;
import java.util.function.Supplier;
import tools.jackson.core.JacksonException;
import tools.jackson.databind.JsonNode;
import tools.jackson.databind.json.JsonMapper;

/** {@link VmProvider} backed by the Multipass CLI ({@code --format json} wherever available). */
public final class MultipassProvider implements VmProvider {

  public static final String PREFIX = "devlab-";

  static final Duration QUICK = Duration.ofSeconds(60);
  static final Duration START_STOP = Duration.ofMinutes(5);
  // Multipass waits for cloud-init too; module VMs download up to ~1.8 GB there (D41). When that
  // takes longer, DefaultLabEngine goes on waiting (D93).
  static final Duration LAUNCH = Duration.ofMinutes(30);

  private static final java.util.regex.Pattern ANSI =
      java.util.regex.Pattern.compile("\u001B\\[[0-9;?]*[A-Za-z]");
  private static final java.util.regex.Pattern SPINNER =
      java.util.regex.Pattern.compile("\\s+[-/|\\\\]{2,}\\s*");
  private static final java.util.regex.Pattern CONTROL =
      java.util.regex.Pattern.compile("\\p{Cntrl}");

  private final CommandRunner runner;
  private final Supplier<Optional<Path>> binary;
  private final JsonMapper json = JsonMapper.builder().build();
  private volatile Boolean snapshotsSupported;

  public MultipassProvider(CommandRunner runner, Supplier<Optional<Path>> binary) {
    this.runner = runner;
    this.binary = binary;
  }

  public static MultipassProvider createDefault() {
    MultipassLocator locator = new MultipassLocator();
    return new MultipassProvider(new ProcessCommandRunner(), locator::find);
  }

  static String instanceName(String name) {
    return PREFIX + Ids.requireVmName(name);
  }

  @Override
  public List<VmStatus> list() {
    JsonNode root = runJson(QUICK, "list", "--format", "json");
    List<VmStatus> result = new ArrayList<>();
    for (JsonNode vm : root.path("list")) {
      String full = vm.path("name").asString("");
      if (!full.startsWith(PREFIX)) {
        continue;
      }
      String name = full.substring(PREFIX.length());
      if (!Ids.isVmName(name)) {
        continue;
      }
      result.add(
          new VmStatus(
              name,
              VmState.fromMultipass(vm.path("state").asString("")),
              firstIpv4(vm.path("ipv4"))));
    }
    return result;
  }

  @Override
  public void launch(VmSpec spec, Path cloudInit, LogSink log) {
    String full = instanceName(spec.name());
    log.line(
        "Creating VM "
            + spec.name()
            + " (Ubuntu "
            + spec.image()
            + ", "
            + spec.resources().cpus()
            + " CPU, "
            + spec.resources().memory()
            + " RAM, "
            + spec.resources().disk()
            + " disk)...");
    // Through stdin, not as a path: the snap-confined Multipass on Linux can't read files in hidden
    // folders of the home directory such as ~/.devlab.
    byte[] userData;
    try {
      userData = Files.readAllBytes(cloudInit);
    } catch (IOException e) {
      throw new UncheckedIOException("Cannot read " + cloudInit, e);
    }
    run(
        LAUNCH,
        userData,
        log,
        "launch",
        spec.image(),
        "--name",
        full,
        "--cpus",
        Integer.toString(spec.resources().cpus()),
        "--memory",
        spec.resources().memory(),
        "--disk",
        spec.resources().disk(),
        "--cloud-init",
        "-",
        "--timeout",
        Long.toString(LAUNCH.minusMinutes(1).toSeconds()));
  }

  @Override
  public void start(String name, LogSink log) {
    log.line("Starting VM " + name + "...");
    run(START_STOP, log, "start", instanceName(name));
  }

  @Override
  public void stop(String name, LogSink log) {
    log.line("Stopping VM " + name + "...");
    run(START_STOP, log, "stop", instanceName(name));
  }

  @Override
  public void delete(String name, LogSink log) {
    log.line("Deleting VM " + name + "...");
    run(START_STOP, log, "delete", "--purge", instanceName(name));
  }

  @Override
  public boolean supportsSnapshots() {
    return snapshotsSupported == null || snapshotsSupported;
  }

  @Override
  public void snapshot(String name, String snapshot, LogSink log) {
    Ids.requireSnapshotName(snapshot);
    log.line("Saving snapshot '" + snapshot + "' of " + name + "...");
    snapshotCommand(log, "snapshot", "--name", snapshot, instanceName(name));
    snapshotsSupported = true;
  }

  @Override
  public void restore(String name, String snapshot, LogSink log) {
    Ids.requireSnapshotName(snapshot);
    log.line("Restoring " + name + " to snapshot '" + snapshot + "'...");
    snapshotCommand(log, "restore", "--destructive", instanceName(name) + "." + snapshot);
  }

  private void snapshotCommand(LogSink log, String... args) {
    try {
      run(START_STOP, log, args);
    } catch (VmException e) {
      String d = e.details().toLowerCase(Locale.ROOT);
      if (d.contains("not supported")
          || d.contains("unsupported")
          || d.contains("unknown command")) {
        snapshotsSupported = false;
        throw new VmException.SnapshotsUnsupported(e.details());
      }
      throw e;
    }
  }

  /**
   * From {@code multipass list}, not {@code info}: {@code info} also logs in to the VM for load and
   * disk figures, with Multipass's own 5 s limit, and so fails for a VM that has only just started.
   */
  @Override
  public Optional<String> ipv4(String name) {
    String plain = Ids.requireVmName(name);
    return list().stream()
        .filter(vm -> vm.name().equals(plain))
        .findFirst()
        .flatMap(VmStatus::ipv4Address);
  }

  @Override
  public ProviderInfo info() {
    String bin = binary.get().map(Path::toString).orElse("");
    if (bin.isEmpty()) {
      return new ProviderInfo("Multipass", "", "", "", "");
    }
    String version = "";
    String daemon = "";
    String driver = "";
    try {
      CommandResult r = exec(QUICK, LogSink.NONE, "version", "--format", "json");
      if (r.ok()) {
        JsonNode v = parse(r.stdout());
        version = v.path("multipass").asString("");
        daemon = v.path("multipassd").asString("");
      }
      CommandResult d = exec(QUICK, LogSink.NONE, "get", "local.driver");
      if (d.ok()) {
        driver = d.stdout().trim();
      }
    } catch (VmException e) {
      // info() feeds doctor, which reports what is missing; it must not throw.
    }
    return new ProviderInfo("Multipass", version, daemon, driver, bin);
  }

  // --- helpers ---

  private JsonNode runJson(Duration timeout, String... args) {
    return parse(run(timeout, LogSink.NONE, args).stdout());
  }

  private JsonNode parse(String stdout) {
    try {
      return json.readTree(stdout);
    } catch (JacksonException e) {
      throw new VmException(
          "Multipass returned output devlab could not read. Try updating Multipass.", stdout);
    }
  }

  private CommandResult run(Duration timeout, LogSink log, String... args) {
    return run(timeout, null, log, args);
  }

  private CommandResult run(Duration timeout, byte[] stdin, LogSink log, String... args) {
    CommandResult r = exec(timeout, stdin, log, args);
    if (r.timedOut()) {
      throw new VmException(
          "Multipass did not finish '"
              + args[0]
              + "' within "
              + timeout.toMinutes()
              + " minutes. Check that your computer isn't overloaded, then try again.");
    }
    if (r.exitCode() != 0) {
      throw translate(args, r.stderr().isBlank() ? r.stdout() : r.stderr());
    }
    return r;
  }

  private CommandResult exec(Duration timeout, LogSink log, String... args) {
    return exec(timeout, null, log, args);
  }

  private CommandResult exec(Duration timeout, byte[] stdin, LogSink log, String... args) {
    Path bin =
        binary
            .get()
            .orElseThrow(() ->
                new VmException(
                    "Multipass is not installed. Install it from https://canonical.com/multipass/install and restart devlab."));
    List<String> cmd = new ArrayList<>(args.length + 1);
    cmd.add(bin.toString());
    cmd.addAll(List.of(args));
    return runner.run(
        cmd,
        stdin,
        timeout,
        line -> {
          String clean = cleanForLog(line);
          if (!clean.isEmpty()) {
            log.line(clean);
          }
        });
  }

  /** Removes terminal control codes and the progress spinner Multipass prints for humans. */
  static String cleanForLog(String line) {
    String s = ANSI.matcher(line).replaceAll("");
    s = CONTROL.matcher(s).replaceAll("");
    return SPINNER.matcher(s).replaceAll(" ").strip();
  }

  static VmException translate(String[] args, String stderr) {
    String s = stderr.toLowerCase(Locale.ROOT);
    if (s.contains("cannot connect to the multipass socket")
        || s.contains("failed to connect")
        || s.contains("multipassd") && s.contains("not running")) {
      return new VmException(
          "Multipass is not running. Start it (Windows: Start menu → Multipass; macOS: open the Multipass app; Linux: sudo snap start multipass) and try again.",
          stderr);
    }
    if (s.contains("does not exist")) {
      String target = args.length > 0 ? args[args.length - 1] : "";
      String name = target.startsWith(PREFIX) ? target.substring(PREFIX.length()) : target;
      return new VmException.NotFound(
          name.contains(".") ? name.substring(0, name.indexOf('.')) : name);
    }
    if (s.contains("virtualization")
        || s.contains("hyper-v") && s.contains("not")
        || s.contains("kvm")) {
      return new VmException(
          "Your computer's virtualization support seems to be off or unavailable. Enable virtualization (VT-x/AMD-V) in the BIOS/UEFI and, on Windows, the Virtual Machine Platform feature.",
          stderr);
    }
    if (s.contains("not enough") || s.contains("insufficient") || s.contains("no space")) {
      return new VmException(
          "Not enough free memory or disk space for this VM. Stop other VMs (VMs page → Stop all), close heavy apps, or switch to the 'lite' profile in Settings.",
          stderr);
    }
    return new VmException("Multipass failed to " + args[0] + ": " + lastLine(stderr), stderr);
  }

  private static String lastLine(String text) {
    String[] lines = text.strip().split("\\R");
    return lines.length == 0 ? "unknown error" : lines[lines.length - 1];
  }

  private static String firstIpv4(JsonNode ipv4) {
    if (ipv4.isArray() && !ipv4.isEmpty()) {
      String ip = ipv4.get(0).asString("");
      return ip.matches("^\\d{1,3}(\\.\\d{1,3}){3}$") ? ip : null;
    }
    return null;
  }
}
