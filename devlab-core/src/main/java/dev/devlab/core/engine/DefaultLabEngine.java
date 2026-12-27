package dev.devlab.core.engine;

import dev.devlab.core.Ids;
import dev.devlab.core.doctor.DoctorReport;
import dev.devlab.core.doctor.DoctorService;
import dev.devlab.core.labs.LabRepository;
import dev.devlab.core.labs.VmCatalog;
import dev.devlab.core.model.CheckItem;
import dev.devlab.core.model.CheckReport;
import dev.devlab.core.model.CheckStatus;
import dev.devlab.core.model.Course;
import dev.devlab.core.model.Course.CourseModule;
import dev.devlab.core.model.Course.LabSummary;
import dev.devlab.core.model.Job;
import dev.devlab.core.model.JobType;
import dev.devlab.core.model.Lab;
import dev.devlab.core.model.LabDefinition;
import dev.devlab.core.model.ModuleInfo;
import dev.devlab.core.model.ScriptRef;
import dev.devlab.core.model.VmState;
import dev.devlab.core.model.VmStatus;
import dev.devlab.core.progress.ProgressStore;
import dev.devlab.core.ssh.ExecResult;
import dev.devlab.core.ssh.RemoteExec;
import dev.devlab.core.ssh.ShellListener;
import dev.devlab.core.ssh.ShellOpener;
import dev.devlab.core.ssh.ShellSession;
import dev.devlab.core.ssh.ShellSize;
import dev.devlab.core.ssh.SshException;
import dev.devlab.core.ssh.SshKeyManager;
import dev.devlab.core.vm.VmException;
import dev.devlab.core.vm.VmProvider;
import java.io.IOException;
import java.io.UncheckedIOException;
import java.nio.file.Files;
import java.nio.file.Path;
import java.time.Clock;
import java.time.Duration;
import java.util.ArrayList;
import java.util.List;
import java.util.Locale;
import java.util.Optional;
import java.util.function.Supplier;
import java.util.regex.Matcher;
import java.util.regex.Pattern;
import java.util.stream.Stream;

/** The lab lifecycle of project.md 8.3–8.5. */
public final class DefaultLabEngine implements LabEngine {

  public static final String CLEAN_SNAPSHOT = "clean";
  static final String RUN_DIR = "/opt/devlab/run/";
  static final String LIB_DIR = "/opt/devlab/lib/";

  /**
   * Which lab a VM was last set up for (decision D13). Inside the VM, so restoring the clean
   * snapshot removes it along with everything else.
   */
  static final String LAB_MARKER = RUN_DIR + "current-lab";

  static final Duration MARKER_TIMEOUT = Duration.ofSeconds(60);
  static final Duration CLOUD_INIT_TIMEOUT = Duration.ofMinutes(30);

  /**
   * A slow first boot (D93): asked every 15 seconds, for about 90 minutes; given up after about 2
   * minutes without an answer. Counted and not timed: a computer may sleep meanwhile.
   */
  static final int FIRST_BOOT_QUESTIONS = 360;

  static final int FIRST_BOOT_NO_ANSWERS = 8;

  /** After so many questions without news (5 minutes), a line says that it goes on. */
  static final int FIRST_BOOT_QUIET = 20;

  /** Not final: tests don't wait. */
  Duration firstBootPause = Duration.ofSeconds(15);

  /** Extra time for the SSH call on top of the in-VM {@code timeout} command. */
  static final Duration GRACE = Duration.ofSeconds(20);

  /** Report exit code when devlab could not reach a VM over SSH (ssh itself uses 255). */
  static final int SSH_FAILED = 255;

  /** Multipass size notation: {@code 1G}, {@code 512M}, {@code 2GiB}, {@code 1.5G}. */
  private static final Pattern SIZE =
      Pattern.compile("(?i)\\s*(\\d+(?:\\.\\d+)?)\\s*([KMGT]?)(?:i?B)?\\s*");

  // devlab-core has no logging library; System.Logger ends up in app.log through Spring Boot.
  private static final System.Logger LOG = System.getLogger(DefaultLabEngine.class.getName());

  /** Everything the engine works with; keeps the constructor readable. */
  public record Deps(
      LabRepository labs,
      VmCatalog vmCatalog,
      VmProvider vms,
      RemoteExec remote,
      ShellOpener shells,
      CloudInitRenderer cloudInit,
      SshKeyManager sshKeys,
      HostKeys hostKeys,
      HostsFileSync hosts,
      JobManager jobs,
      ProgressStore progress,
      DoctorService doctor,
      Supplier<String> userProfile,
      Clock clock) {}

  private final Deps d;
  private final CheckOutputParser parser = new CheckOutputParser();

  public DefaultLabEngine(Deps deps) {
    this.d = deps;
  }

  @Override
  public JobManager jobs() {
    return d.jobs();
  }

  // ---------------------------------------------------------------- read-only

  @Override
  public Course course() {
    List<CourseModule> modules = new ArrayList<>();
    for (ModuleInfo m : d.labs().course().modules()) {
      List<LabSummary> labs =
          d.labs().labs().stream()
              .filter(l -> l.definition().module() == m.id())
              .map(l -> {
                LabDefinition def = l.definition();
                var progress = d.progress().get(def.id());
                return new LabSummary(
                    def.id(),
                    def.title(),
                    def.difficulty(),
                    def.minutes(),
                    def.requires(),
                    progress.status(),
                    progress.startedAt());
              })
              .toList();
      modules.add(new CourseModule(m, labs));
    }
    return new Course(modules);
  }

  @Override
  public LabDetail lab(String labId, Locale locale) {
    Lab lab = find(labId);
    String readme =
        readLocalized(lab.dir(), "README", locale)
            .orElseThrow(() -> new LabNotFoundException("README of lab " + labId));
    String tutorial = readLocalized(lab.dir(), "TUTORIAL", locale).orElse(null);
    return new LabDetail(
        lab, readme, tutorial, lab.definition().hints().size(), d.progress().get(labId));
  }

  @Override
  public String hint(String labId, int index, Locale locale) {
    Lab lab = find(labId);
    List<String> hints = lab.definition().hints();
    if (index < 1 || index > hints.size()) {
      throw new LabNotFoundException("Hint " + index + " of lab " + labId);
    }
    Path file = lab.dir().resolve(hints.get(index - 1)).normalize();
    if (!file.startsWith(lab.dir())) {
      throw new LabNotFoundException("Hint " + index + " of lab " + labId);
    }
    String name = file.getFileName().toString();
    String base = name.endsWith(".md") ? name.substring(0, name.length() - 3) : name;
    String text =
        readLocalized(file.getParent(), base, locale)
            .orElseThrow(() -> new LabNotFoundException("Hint " + index + " of lab " + labId));
    d.progress().recordHint(labId, index);
    return text;
  }

  @Override
  public List<VmStatus> vms() {
    return d.vms().list();
  }

  @Override
  public DoctorReport doctor() {
    return d.doctor().run();
  }

  @Override
  public ShellSession openShell(String vmName, ShellSize size, ShellListener listener) {
    Ids.requireVmName(vmName);
    VmStatus vm =
        d.vms()
            .status(vmName)
            .filter(v -> v.state() == VmState.RUNNING)
            .orElseThrow(() ->
                new LabFailedException(
                    "VM '" + vmName + "' is not running. Click Start on the lab first."));
    return d.shells().open(vm.name(), size, listener);
  }

  // ---------------------------------------------------------------- jobs

  @Override
  public Job start(String labId) {
    Lab lab = find(labId);
    return d.jobs()
        .submit(
            JobType.START,
            labId,
            log -> {
              announceVms(lab, log);
              boolean resumed = prepareVms(lab, false, log);
              if (!resumed) {
                runSetup(lab, log);
                writeMarkers(lab);
              }
              d.progress().markStarted(labId);
              return resumed
                  ? "Lab ready. Continuing where you left off; click Reset to start over."
                  : "Lab ready. Read the task and use the terminal; click Check when you're done.";
            });
  }

  @Override
  public Job reset(String labId) {
    Lab lab = find(labId);
    return d.jobs()
        .submit(
            JobType.RESET,
            labId,
            log -> {
              announceVms(lab, log);
              prepareVms(lab, true, log);
              runSetup(lab, log);
              writeMarkers(lab);
              d.progress().markStarted(labId);
              return "Lab reset to a clean state.";
            });
  }

  @Override
  public Job stopAll() {
    return d.jobs()
        .submit(
            JobType.STOP_ALL,
            null,
            log -> {
              int stopped = 0;
              for (VmStatus vm : d.vms().list()) {
                if (vm.state() == VmState.RUNNING || vm.state() == VmState.STARTING) {
                  d.vms().stop(vm.name(), log);
                  stopped++;
                }
              }
              return stopped == 0
                  ? "No devlab VMs were running."
                  : "Stopped " + stopped + " VM(s).";
            });
  }

  @Override
  public Job deleteAllVms() {
    return d.jobs()
        .submit(
            JobType.DELETE_ALL,
            null,
            log -> {
              int deleted = 0;
              for (VmStatus vm : d.vms().list()) {
                d.vms().delete(vm.name(), log);
                d.hostKeys().forget(vm.name());
                deleted++;
              }
              return deleted == 0
                  ? "There were no devlab VMs."
                  : "Deleted " + deleted + " VM(s). They are recreated when you start a lab.";
            });
  }

  // ---------------------------------------------------------------- check

  @Override
  public CheckReport check(String labId) {
    Lab lab = find(labId);
    d.jobs()
        .running()
        .ifPresent(job -> {
          throw new JobBusyException(job);
        });
    List<ScriptRef> refs = lab.definition().check();
    for (ScriptRef ref : refs) {
      Optional<VmStatus> vm = d.vms().status(ref.on());
      if (vm.isEmpty() || vm.get().state() != VmState.RUNNING) {
        return report(
            labId,
            List.of(
                new CheckItem(
                    CheckStatus.FAIL, "VM '" + ref.on() + "' is not running. Click Start first.")),
            -1);
      }
    }
    List<CheckItem> items = new ArrayList<>();
    int exitCode = 0;
    for (ScriptRef ref : refs) {
      int exit;
      try {
        exit = runCheck(lab, ref, items);
      } catch (SshException e) {
        // A lab can cut devlab's own SSH access (firewall, sshd, resolver: 2.3, 2.11, 2.12).
        // Report it like any failed check instead of an error page; the other VMs still count.
        // The cause (timeout, lost connection, a host key that no longer matches) goes to the
        // log only: it helps a lab author, and a key mismatch must stay visible somewhere.
        LOG.log(System.Logger.Level.WARNING, "Check on VM " + ref.on() + " could not use SSH", e);
        items.add(new CheckItem(CheckStatus.FAIL, lockedOut(ref.on())));
        exit = SSH_FAILED;
      }
      if (exitCode == 0) {
        exitCode = exit;
      }
    }
    CheckReport report = report(labId, items, exitCode);
    d.progress().recordCheck(labId, report.passed());
    return report;
  }

  /** Runs one check script and adds its results to {@code items}; returns its exit code. */
  private int runCheck(Lab lab, ScriptRef ref, List<CheckItem> items) {
    upload(lab, ref, 0700);
    ExecResult r =
        d.remote()
            .exec(
                ref.on(),
                scriptCommand(lab, ref),
                Duration.ofSeconds(ref.timeoutSeconds()).plus(GRACE),
                LogSink.NONE);
    List<CheckItem> parsed = parser.parse(r.output());
    items.addAll(parsed);
    // `timeout` exits 124 when it had to stop the script.
    if (r.timedOut() || r.exitCode() == 124 || r.exitCode() == 137) {
      items.add(
          new CheckItem(
              CheckStatus.FAIL,
              "The check on "
                  + ref.on()
                  + " did not finish within "
                  + ref.timeoutSeconds()
                  + " seconds."));
      return r.exitCode() == 0 ? 124 : r.exitCode();
    }
    if (parsed.isEmpty()) {
      items.add(
          new CheckItem(
              CheckStatus.FAIL,
              "The check on "
                  + ref.on()
                  + " printed no results (exit code "
                  + r.exitCode()
                  + "). This is a bug in the lab; please report it."));
      return r.exitCode() == 0 ? 1 : r.exitCode();
    }
    return r.exitCode();
  }

  static String lockedOut(String vm) {
    return "devlab could not reach "
        + vm
        + " over SSH, so this part of the check could not run. A firewall or SSH change on "
        + vm
        + " may have locked devlab out: undo it if a terminal to "
        + vm
        + " is still open, or click Reset to start the lab over.";
  }

  private CheckReport report(String labId, List<CheckItem> items, int exitCode) {
    boolean anyPass = items.stream().anyMatch(i -> i.status() == CheckStatus.PASS);
    boolean anyFail = items.stream().anyMatch(i -> i.status() == CheckStatus.FAIL);
    return new CheckReport(
        labId, items, exitCode, exitCode == 0 && anyPass && !anyFail, d.clock().instant());
  }

  // ---------------------------------------------------------------- start / reset internals

  /**
   * Gets every lab VM running (project.md 8.3, decision D13). Returns true when the lab can simply
   * continue: no VM was created or reset, and every VM was last set up for this very lab. Otherwise
   * all lab VMs end up clean (created, restored or recreated) and setup must run.
   */
  private boolean prepareVms(Lab lab, boolean reset, LogSink log) {
    List<String> needed = lab.definition().vms();
    for (VmStatus vm : d.vms().list()) {
      if (!needed.contains(vm.name()) && vm.state() == VmState.RUNNING) {
        log.line("Stopping " + vm.name() + " (not used by this lab) to free memory.");
        d.vms().stop(vm.name(), log);
      }
    }
    List<String> clean = new ArrayList<>();
    List<String> missing =
        needed.stream().distinct().filter(n -> d.vms().status(n).isEmpty()).toList();
    for (String name : needed) {
      Optional<VmStatus> status = d.vms().status(name);
      if (status.isEmpty()) {
        if (missing.size() > 1) {
          log.line(
              "Creating VM " + (missing.indexOf(name) + 1) + " of " + missing.size() + ": " + name);
        }
        createVm(name, log);
        clean.add(name);
      } else if (reset) {
        resetVm(name, status.get(), log);
        clean.add(name);
      } else if (status.get().state() != VmState.RUNNING) {
        d.vms().start(name, log);
      } else {
        log.line("VM " + name + " is already running.");
      }
    }
    if (!reset) {
      List<String> used = needed.stream().filter(n -> !clean.contains(n)).toList();
      boolean sameLab = used.stream().allMatch(n -> lab.id().equals(marker(n)));
      if (clean.isEmpty() && sameLab) {
        d.hosts().sync(needed, log);
        log.line("Continuing where you left off (click Reset to start this lab over).");
        return true;
      }
      for (String name : used) {
        log.line("Resetting " + name + " to a clean state for this lab.");
        resetVm(name, d.vms().status(name).orElseThrow(), log);
      }
    }
    d.hosts().sync(needed, log);
    return false;
  }

  /** First line of Start/Reset: which VMs the lab uses and about how much memory they take. */
  private void announceVms(Lab lab, LogSink log) {
    List<String> names = lab.definition().vms();
    // Sizes for the current Settings profile; VMs created under another profile keep their own
    // size (D10), hence "about". Only a hint: a broken VM file must not stop Start here.
    long megabytes = 0;
    try {
      String profile = d.userProfile().get();
      for (String name : names) {
        long one = megabytes(d.vmCatalog().spec(name, profile).resources().memory());
        if (one <= 0) {
          megabytes = 0;
          break;
        }
        megabytes += one;
      }
    } catch (RuntimeException e) {
      megabytes = 0;
    }
    log.line(
        "This lab uses "
            + names.size()
            + (names.size() == 1 ? " VM: " : " VMs: ")
            + String.join(", ", names)
            + (megabytes > 0 ? " (about " + gigabytes(megabytes) + " of memory)." : "."));
  }

  /** Multipass size notation ({@code 1G}, {@code 512M}, {@code 2GiB}) in MiB; 0 if unreadable. */
  static long megabytes(String size) {
    Matcher m = SIZE.matcher(size == null ? "" : size);
    if (!m.matches()) {
      return 0;
    }
    double value = Double.parseDouble(m.group(1));
    double factor =
        switch (m.group(2).toUpperCase(Locale.ROOT)) {
          case "K" -> 1.0 / 1024;
          case "G" -> 1024;
          case "T" -> 1024 * 1024;
          case "M" -> 1;
          default -> 1.0 / (1024 * 1024); // plain bytes
        };
    return Math.round(value * factor);
  }

  /** {@code 3072} → "3 GB", {@code 1536} → "1.5 GB". */
  static String gigabytes(long megabytes) {
    return megabytes % 1024 == 0
        ? megabytes / 1024 + " GB"
        : String.format(Locale.ROOT, "%.1f GB", megabytes / 1024.0);
  }

  /** The lab the VM was last set up for, or "" if none (fresh VM, or set up by an older devlab). */
  private String marker(String vm) {
    ExecResult r =
        d.remote()
            .exec(vm, "cat " + LAB_MARKER + " 2>/dev/null || true", MARKER_TIMEOUT, LogSink.NONE);
    return r.ok() ? r.output().strip() : "";
  }

  private void writeMarkers(Lab lab) {
    byte[] id =
        (Ids.requireLabId(lab.id()) + "\n").getBytes(java.nio.charset.StandardCharsets.UTF_8);
    for (String vm : lab.definition().vms()) {
      d.remote().upload(vm, LAB_MARKER, id, 0644);
    }
  }

  static String firstStart(String vm) {
    return "First start of "
        + vm
        + ": it installs software and may download a lot. This takes some minutes, on a slow"
        + " connection an hour or more. Leave devlab open and your computer awake. Next starts are"
        + " fast.";
  }

  private void createVm(String name, LogSink log) {
    Path cloudInit = d.cloudInit().render(name, d.sshKeys().publicKeyLine());
    // Before launch: Multipass itself waits for cloud-init and prints nothing meanwhile (D41).
    log.line(firstStart(name));
    try {
      d.vms().launch(d.vmCatalog().spec(name, d.userProfile().get()), cloudInit, log);
    } catch (VmException e) {
      // Multipass waits for cloud-init itself and may run out of time: then there is a VM to ask.
      if (!waitForSlowFirstBoot(name, log)) {
        showFirstBootLog(name, log);
        throw e;
      }
    }
    d.hostKeys().forget(name);
    log.line("Waiting for " + name + " to finish its first-boot setup (cloud-init)...");
    ExecResult r =
        d.remote().exec(name, "cloud-init status --wait", CLOUD_INIT_TIMEOUT, log.prefixed("  "));
    // Exit code 2 means "done, with recoverable warnings" (e.g. a deprecated key); that's fine.
    if (r.timedOut() || (r.exitCode() != 0 && r.exitCode() != 2)) {
      showFirstBootLog(name, log);
      throw new LabFailedException(
          "VM " + name + " did not finish its first-boot setup. Click Reset to recreate it.");
    }
    if (d.vms().supportsSnapshots()) {
      try {
        d.vms().stop(name, log);
        d.vms().snapshot(name, CLEAN_SNAPSHOT, log);
      } catch (VmException.SnapshotsUnsupported e) {
        log.line(
            "Snapshots are not available with this VM driver; Reset will recreate VMs instead (slower).");
      }
      d.vms().start(name, log);
    }
  }

  /** What cloud-init says, and what the VM's scripts have said about their downloads so far. */
  private static final String FIRST_BOOT_PROGRESS =
      "cloud-init status 2>/dev/null;"
          + " grep -E '^(Downloading|devlab:) ' /var/log/cloud-init-output.log 2>/dev/null";

  /**
   * Multipass stops waiting for a first boot after 30 minutes, but on a slow connection the VM may
   * still be downloading. If the job failed now, the next Start would delete the VM and download
   * everything again, and that never ends. So devlab asks the VM itself, and shows its progress
   * (D93). Many short questions instead of one long command: a connection that breaks or a computer
   * that sleeps for a while doesn't matter.
   *
   * @return whether the first boot is or was at work, so that its own result counts; false when
   *     there is nothing to wait for, and the launch has failed
   */
  private boolean waitForSlowFirstBoot(String name, LogSink log) {
    if (!mayBeBooting(name)) {
      return false;
    }
    log.line("Multipass has stopped waiting. Asking " + name + " itself...");
    d.hostKeys().forget(name);
    boolean atWork = false;
    int shown = 0;
    int quiet = 0;
    int noAnswer = 0;
    for (int i = 0; i < FIRST_BOOT_QUESTIONS && noAnswer < FIRST_BOOT_NO_ANSWERS; i++) {
      if (i > 0 && !sleep(firstBootPause)) {
        return atWork;
      }
      List<String> answer = askFirstBoot(name);
      if (answer.isEmpty()) {
        noAnswer++;
        continue;
      }
      noAnswer = 0;
      boolean done = answer.getFirst().equals("status: done");
      if (!done && !answer.getFirst().equals("status: running")) {
        return atWork; // e.g. "status: error"
      }
      if (!atWork) {
        atWork = true;
        log.line("The first boot of " + name + " goes on. That's all right: devlab waits for it.");
      }
      // The first line is the status.
      List<String> news = answer.subList(Math.min(shown + 1, answer.size()), answer.size());
      news.forEach(log.prefixed("  ")::line);
      shown += news.size();
      if (done) {
        return true;
      }
      quiet = news.isEmpty() ? quiet + 1 : 0;
      if (quiet == FIRST_BOOT_QUIET) {
        quiet = 0;
        log.line("  still at work...");
      }
    }
    return atWork;
  }

  /** Whether there is a VM to ask. Multipass gets three tries: it may be busy at this moment. */
  private boolean mayBeBooting(String name) {
    for (int i = 0; i < 3 && (i == 0 || sleep(firstBootPause)); i++) {
      try {
        Optional<VmState> state = d.vms().status(name).map(VmStatus::state);
        if (state.isEmpty()) {
          return false;
        }
        if (state.get() == VmState.RUNNING || state.get() == VmState.STARTING) {
          return true;
        }
      } catch (RuntimeException e) {
        // As above: must not hide why the launch failed.
        LOG.log(System.Logger.Level.WARNING, "Could not get the state of VM " + name, e);
      }
    }
    return false;
  }

  /** The status first, then the lines about downloads; empty when the VM doesn't answer. */
  private List<String> askFirstBoot(String name) {
    try {
      return d.remote()
          .exec(name, FIRST_BOOT_PROGRESS, Duration.ofSeconds(30), LogSink.NONE)
          .output()
          .lines()
          .dropWhile(l -> !l.startsWith("status: "))
          .toList();
    } catch (RuntimeException e) {
      LOG.log(System.Logger.Level.INFO, "No answer from the first boot of VM " + name + ": " + e);
      return List.of();
    }
  }

  private static boolean sleep(Duration time) {
    try {
      Thread.sleep(time);
      return true;
    } catch (InterruptedException e) {
      Thread.currentThread().interrupt();
      return false;
    }
  }

  /**
   * cloud-init's own list of errors, apt's errors, and the end of the log. All three: what
   * cloud-init itself failed at early is long gone from the end of the log.
   */
  private static final String FIRST_BOOT_LOG =
      "cloud-init status --long 2>/dev/null | sed -n '/^errors:/,$p';"
          + " grep -E '^(E|W|Err:[0-9]+):? ' /var/log/cloud-init-output.log | tail -n 10;"
          + " echo ...; tail -n 25 /var/log/cloud-init-output.log";

  /**
   * Why a first boot failed, e.g. which download: the next Reset deletes the VM with its log. Only
   * helps to explain a failure, so nothing that goes wrong here may hide that failure.
   */
  private void showFirstBootLog(String name, LogSink log) {
    try {
      if (d.vms().status(name).filter(vm -> vm.state() == VmState.RUNNING).isEmpty()) {
        return;
      }
      d.hostKeys().forget(name);
      log.line("The errors and the last lines of its first boot:");
      d.remote().exec(name, FIRST_BOOT_LOG, Duration.ofSeconds(30), log.prefixed("  "));
    } catch (RuntimeException e) {
      LOG.log(System.Logger.Level.WARNING, "Could not read the first-boot log of VM " + name, e);
      log.line("  (its log can't be read)");
    }
  }

  private void resetVm(String name, VmStatus status, LogSink log) {
    if (d.vms().supportsSnapshots()) {
      try {
        if (status.state() != VmState.STOPPED) {
          d.vms().stop(name, log);
        }
        d.vms().restore(name, CLEAN_SNAPSHOT, log);
        d.vms().start(name, log);
        return;
      } catch (VmException e) {
        log.line(
            "Could not restore the snapshot (" + e.getMessage() + "). Recreating the VM instead.");
      }
    } else {
      log.line(
          "Recreating "
              + name
              + " (snapshots are not available with this VM driver; this takes a few minutes).");
    }
    d.vms().delete(name, log);
    createVm(name, log);
  }

  /** Setup scripts in lab.yaml order (D14); each VM gets the check library first. */
  private void runSetup(Lab lab, LogSink log) {
    for (String vm : lab.definition().vms()) {
      uploadLib(vm);
    }
    List<String> filesCopied = new ArrayList<>();
    boolean several = lab.definition().setup().size() > 1;
    for (ScriptRef ref : lab.definition().setup()) {
      String where = several ? " (" + scriptName(ref) + ")" : "";
      log.line("Preparing the lab on " + ref.on() + where + "...");
      upload(lab, ref, 0700);
      if (!filesCopied.contains(ref.on())) {
        uploadFilesDir(lab, ref.on());
        filesCopied.add(ref.on());
      }
      ExecResult r =
          d.remote()
              .exec(
                  ref.on(),
                  scriptCommand(lab, ref),
                  Duration.ofSeconds(ref.timeoutSeconds()).plus(GRACE),
                  log.prefixed("  "));
      if (r.timedOut() || r.exitCode() == 124) {
        throw new LabFailedException(
            "Lab setup on "
                + ref.on()
                + " did not finish within "
                + ref.timeoutSeconds()
                + " seconds. Click Reset to try again.");
      }
      if (r.exitCode() != 0) {
        throw new LabFailedException(
            "Lab setup on "
                + ref.on()
                + " failed (exit code "
                + r.exitCode()
                + "). See the log above, then click Reset.");
      }
    }
  }

  /** {@code timeout} inside the VM makes sure a hung script is killed, not just abandoned. */
  static String scriptCommand(Lab lab, ScriptRef ref) {
    String dir = RUN_DIR + Ids.requireLabId(lab.id());
    return "cd "
        + dir
        + " && timeout -k 10 "
        + ref.timeoutSeconds()
        + " bash "
        + dir
        + "/"
        + scriptName(ref);
  }

  private static String scriptName(ScriptRef ref) {
    return Path.of(ref.script()).getFileName().toString();
  }

  private void upload(Lab lab, ScriptRef ref, int mode) {
    Path script = lab.dir().resolve(ref.script()).normalize();
    if (!script.startsWith(lab.dir())) {
      throw new LabFailedException(
          "Lab " + lab.id() + " is broken: script outside the lab folder.");
    }
    d.remote().upload(ref.on(), RUN_DIR + lab.id() + "/" + scriptName(ref), readLf(script), mode);
  }

  /** Optional {@code files/} folder next to the scripts: copied as data for setup to use. */
  private void uploadFilesDir(Lab lab, String vm) {
    Path files = lab.dir().resolve("files");
    if (!Files.isDirectory(files)) {
      return;
    }
    try (Stream<Path> walk = Files.walk(files)) {
      for (Path f : walk.filter(Files::isRegularFile).sorted().toList()) {
        String rel = files.relativize(f).toString().replace('\\', '/');
        d.remote().upload(vm, RUN_DIR + lab.id() + "/files/" + rel, Files.readAllBytes(f), 0644);
      }
    } catch (IOException e) {
      throw new UncheckedIOException(e);
    }
  }

  private void uploadLib(String vm) {
    Path lib = d.labs().content().vmLib();
    if (!Files.isDirectory(lib)) {
      return;
    }
    try (Stream<Path> files = Files.list(lib)) {
      for (Path f : files.filter(Files::isRegularFile).sorted().toList()) {
        d.remote().upload(vm, LIB_DIR + f.getFileName(), readLf(f), 0755);
      }
    } catch (IOException e) {
      throw new UncheckedIOException(e);
    }
  }

  /** Scripts run in Linux: strip CR in case a Windows checkout converted them. */
  private static byte[] readLf(Path file) {
    try {
      byte[] raw = Files.readAllBytes(file);
      String text = new String(raw, java.nio.charset.StandardCharsets.UTF_8);
      return text.indexOf('\r') < 0
          ? raw
          : text.replace("\r\n", "\n").getBytes(java.nio.charset.StandardCharsets.UTF_8);
    } catch (IOException e) {
      throw new UncheckedIOException(e);
    }
  }

  // ---------------------------------------------------------------- helpers

  private Lab find(String labId) {
    return d.labs()
        .find(labId)
        .orElseThrow(() -> new LabNotFoundException("Lab " + (Ids.isLabId(labId) ? labId : "")));
  }

  /** {@code <base>.<lang>.md} if it exists, else {@code <base>.md}. */
  private static Optional<String> readLocalized(Path dir, String base, Locale locale) {
    try {
      if (locale != null && !locale.getLanguage().isEmpty() && !locale.getLanguage().equals("en")) {
        Path localized = dir.resolve(base + "." + locale.getLanguage() + ".md");
        if (Files.isRegularFile(localized)) {
          return Optional.of(Files.readString(localized));
        }
      }
      Path fallback = dir.resolve(base + ".md");
      return Files.isRegularFile(fallback)
          ? Optional.of(Files.readString(fallback))
          : Optional.empty();
    } catch (IOException e) {
      throw new UncheckedIOException(e);
    }
  }
}
