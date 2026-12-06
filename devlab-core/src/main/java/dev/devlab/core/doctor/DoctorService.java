package dev.devlab.core.doctor;

import dev.devlab.core.doctor.DoctorCheck.Level;
import dev.devlab.core.vm.ProviderInfo;
import dev.devlab.core.vm.VmException;
import dev.devlab.core.vm.VmProvider;
import java.nio.file.Path;
import java.util.ArrayList;
import java.util.List;
import java.util.Locale;
import java.util.function.BooleanSupplier;

/** Checks the host can run labs (project.md 8.9). Never throws: every problem becomes a line. */
public final class DoctorService {

  static final long GB = 1024L * 1024 * 1024;
  // Machines sold as "8 GB" report a bit less to the OS.
  static final long MIN_RAM = 7 * GB;
  static final long RECOMMENDED_RAM = 15 * GB;
  static final long LITE_BELOW = 12 * GB;
  static final long MIN_DISK = 10 * GB;
  static final long RECOMMENDED_DISK = 30 * GB;

  private final VmProvider vms;
  private final SystemInfo system;
  private final Path dataDir;
  private final BooleanSupplier sshKeyExists;

  public DoctorService(
      VmProvider vms, SystemInfo system, Path dataDir, BooleanSupplier sshKeyExists) {
    this.vms = vms;
    this.system = system;
    this.dataDir = dataDir;
    this.sshKeyExists = sshKeyExists;
  }

  public DoctorReport run() {
    List<DoctorCheck> checks = new ArrayList<>();
    multipass(checks);
    long ram = system.totalMemoryBytes();
    checks.add(ram(ram));
    int cores = system.cpuCores();
    checks.add(
        cores >= 4
            ? new DoctorCheck("cpu", "CPU cores", Level.OK, cores + " cores", "")
            : new DoctorCheck(
                "cpu",
                "CPU cores",
                Level.WARN,
                cores + " cores (4 or more recommended)",
                "Labs will work but VMs start more slowly. Close other heavy apps while practicing."));
    checks.add(disk(system.freeDiskBytes(dataDir)));
    checks.add(
        sshKeyExists.getAsBoolean()
            ? new DoctorCheck("ssh-key", "devlab SSH key", Level.OK, "Present", "")
            : new DoctorCheck(
                "ssh-key",
                "devlab SSH key",
                Level.OK,
                "Will be created when you start your first lab",
                ""));
    return new DoctorReport(checks, recommendedProfile(ram));
  }

  /** "lite" below 12 GB of RAM (project.md 7.1), otherwise "standard". */
  public static String recommendedProfile(long ramBytes) {
    return ramBytes > 0 && ramBytes < LITE_BELOW ? "lite" : "standard";
  }

  private void multipass(List<DoctorCheck> checks) {
    ProviderInfo info = vms.info();
    if (info.binary().isEmpty()) {
      checks.add(
          new DoctorCheck(
              "multipass",
              "Multipass installed",
              Level.FAIL,
              "Multipass was not found on this computer.",
              installHint()));
      return;
    }
    boolean windows = system.osName().toLowerCase(Locale.ROOT).contains("win");
    String version = info.version().isEmpty() ? "unknown version" : "version " + info.version();
    if (windows && !info.version().isEmpty() && compareVersions(info.version(), "1.17") < 0) {
      checks.add(
          new DoctorCheck(
              "multipass",
              "Multipass installed",
              Level.WARN,
              version,
              "Update Multipass to 1.17 or newer: older Windows versions depend on Hyper-V or VirtualBox drivers that are being retired. "
                  + installHint()));
    } else {
      checks.add(
          new DoctorCheck(
              "multipass",
              "Multipass installed",
              Level.OK,
              version + (info.driver().isEmpty() ? "" : ", driver " + info.driver()),
              ""));
    }
    try {
      vms.list();
      checks.add(
          new DoctorCheck("multipass-daemon", "Multipass is running", Level.OK, "Reachable", ""));
    } catch (VmException e) {
      checks.add(
          new DoctorCheck(
              "multipass-daemon",
              "Multipass is running",
              Level.FAIL,
              e.getMessage(),
              "Start Multipass, then click Re-check."));
    }
  }

  private static DoctorCheck ram(long ram) {
    String title = "Memory (RAM)";
    if (ram <= 0) {
      return new DoctorCheck(
          "ram", title, Level.WARN, "Unknown", "devlab needs at least 8 GB of RAM.");
    }
    String gb = String.format(Locale.ROOT, "%.1f GB", ram / (double) GB);
    if (ram < MIN_RAM) {
      return new DoctorCheck(
          "ram", title, Level.FAIL, gb, "devlab needs at least 8 GB of RAM to run lab VMs.");
    }
    if (ram < RECOMMENDED_RAM) {
      return new DoctorCheck(
          "ram",
          title,
          Level.WARN,
          gb + " (16 GB recommended)",
          "Use the 'lite' profile in Settings and close other apps during labs with several VMs.");
    }
    return new DoctorCheck("ram", title, Level.OK, gb, "");
  }

  private static DoctorCheck disk(long free) {
    String title = "Free disk space";
    if (free < 0) {
      return new DoctorCheck(
          "disk", title, Level.WARN, "Unknown", "Make sure at least 30 GB are free.");
    }
    String gb = (free / GB) + " GB free";
    if (free < MIN_DISK) {
      return new DoctorCheck(
          "disk", title, Level.FAIL, gb, "Free up disk space: each lab VM needs 10–15 GB.");
    }
    if (free < RECOMMENDED_DISK) {
      return new DoctorCheck(
          "disk",
          title,
          Level.WARN,
          gb + " (30 GB recommended)",
          "Labs with several VMs may run out of space. Delete VMs you no longer need on the VMs page.");
    }
    return new DoctorCheck("disk", title, Level.OK, gb, "");
  }

  private String installHint() {
    String os = system.osName().toLowerCase(Locale.ROOT);
    if (os.contains("win")) {
      return "Download and install Multipass from https://canonical.com/multipass/install, then restart devlab.";
    }
    if (os.contains("mac")) {
      return "Install Multipass: brew install --cask multipass (or download it from https://canonical.com/multipass/install).";
    }
    return "Install Multipass: sudo snap install multipass";
  }

  /** Compares dotted versions, ignoring suffixes like {@code +win}. */
  static int compareVersions(String a, String b) {
    String[] pa = a.split("[^0-9.]", 2)[0].split("\\.");
    String[] pb = b.split("[^0-9.]", 2)[0].split("\\.");
    for (int i = 0; i < Math.max(pa.length, pb.length); i++) {
      int x = i < pa.length && !pa[i].isEmpty() ? Integer.parseInt(pa[i]) : 0;
      int y = i < pb.length && !pb[i].isEmpty() ? Integer.parseInt(pb[i]) : 0;
      if (x != y) {
        return Integer.compare(x, y);
      }
    }
    return 0;
  }
}
